import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import { z } from "zod";
import {
	GlobalTripFixture, LocalSqlSession, readLocalSupabaseStatus,
	type GlobalTripActor, type ReadyGlobalTripFixture,
} from "./global_trip_test_support";
import {
	cancelArgs, confirmArgs, expense, openArgs, openBatch, readBook, readPreview, result, sql, success,
} from "./settlement_batch_support";

let fixture: GlobalTripFixture;
let f: ReadyGlobalTripFixture;
let observer: Bun.SQL | undefined;
beforeEach(async () => {
	fixture = new GlobalTripFixture();
	await fixture.initialize();
	f = fixture.ready();
}, 60_000);
afterEach(async () => {
	try {
		await observer?.close();
	} finally {
		observer = undefined;
		expect(await fixture.cleanup()).toBe(0);
	}
}, 60_000);

type Command = {
	readonly actor: GlobalTripActor;
	readonly name: "open_settlement_batch" | "request_batch_cancel" | "confirm_settlement_transfer" |
		"ack_batch_reversal" | "set_direct_receipt";
	readonly args: Readonly<Record<string, string | boolean>>;
};

function observations() {
	if (!observer) {
		const url = readLocalSupabaseStatus().databaseUrl;
		if (!url) throw new TypeError("local_database_url_missing");
		observer = new Bun.SQL(url, { max: 1 });
	}
	return observer;
}

// Observe each wait from a separate backend without launching status + psql per poll.
async function assertBlocked(pid: number) {
	const db = observations();
	for (let attempt = 0; attempt < 200; attempt++) {
		const rows = await db<{ pid: number; xid: string; blocked: boolean }[]>`
			select distinct w.pid, w.transactionid::text as xid,
				${pid}::int = any(pg_blocking_pids(w.pid)) as blocked
			from pg_locks w join pg_locks h using (transactionid)
			where h.pid = ${pid} and h.locktype = 'transactionid' and h.granted
				and w.locktype = 'transactionid' and not w.granted`;
		if (rows.length) {
			expect(rows).toHaveLength(1);
			expect(rows[0].pid).toBeGreaterThan(0);
			expect(rows[0].xid).toMatch(/^\d+$/);
			expect(rows[0].blocked).toBe(true);
			return;
		}
		await Bun.sleep(10);
	}
	throw new Error("settlement_waiter_not_observed");
}

// The first authenticated backend retains the actual mutation/locks. Start
// the second via HTTP, require its xid wait on that exact PID, then commit.
async function whileLocked<T>(first: Command, submit: () => PromiseLike<T>) {
	const session = await LocalSqlSession.open();
	try {
		const params = Object.entries(first.args).map(([key, value]) => {
			const name = z.string().regex(/^p_[a-z_]+$/).parse(key);
			const arg = z.string().regex(/^(?:[0-9a-f-]+|true|false|returned|mistaken)$/).parse(String(value));
			return `${name}=>'${arg}'`;
		});
		await session.send(`begin;
			set local role authenticated;
			set local request.jwt.claim.sub='${first.actor.id}';
			select 'PID:'||pg_backend_pid();
			select 'FIRST:'||public.${first.name}(${params.join(",")})::text;`);
		const ready = await session.waitFor(/^FIRST:(\{.+\})$/m);
		const pid = z.coerce.number().int().positive().parse(ready.output.match(/PID:(\d+)/)?.[1]);
		const committed: unknown = JSON.parse(ready.match[1]);
		const waiter = Promise.resolve(submit());
		try {
			await assertBlocked(pid);
			await session.close(true);
			return { first: committed, second: await waiter };
		} finally {
			await session.close();
			await waiter;
		}
	} finally {
		await session.close();
	}
}

function overlap(first: Command, second: Command) {
	return whileLocked(first, () => second.actor.client.rpc(second.name, second.args));
}

async function audit() {
	const rows = await observations()`select count(distinct b.id), count(distinct s.participant_id), count(distinct t.id),
		count(distinct t.id) filter(where t.received_at is not null),
		count(distinct t.id) filter(where t.reversed_at is not null),count(distinct e.event_id)
		from private.settlement_batches b join private.settlement_batch_shares s on s.batch_id=b.id
		join private.settlement_transfers t on t.batch_id=b.id join private.settlement_events e on e.batch_id=b.id
		where b.trip_id=${f.trip.id}`.values();
	expect(rows).toHaveLength(1);
	return rows[0].join("|");
}

describe("double-confirm", () => {
	it("rejects a creator PATCH already waiting on the original at allocation time", async () => {
		const { owner, viewer } = f;
		const id = await expense(f, { payer: viewer, shares: [[owner, 100]] });
		const args = openArgs(f, (await readPreview(f)).revision);
		const raced = await whileLocked({ actor: owner, name: "open_settlement_batch", args },
			() => owner.client.from("expenses").update({ title: "interleaved" }).eq("id", id).select("id"));
		expect(raced.second.error?.message).toBe("expense_locked");
		expect(raced.second.data).toBeNull();
		expect(sql(`select title from public.expenses where id='${id}'`)).toBe("shared");
		expect(await audit()).toBe("1|1|1|0|0|1");
	});

	it("two recipients on one version cannot prematurely close the other's route", async () => {
		const { owner, viewer, editor } = f;
		await expense(f, { payer: viewer, shares: [[owner, 7]] });
		await expense(f, { payer: editor, shares: [[owner, 4]] });
		const b = await openBatch(f);
		const [first, second] = b.transfers;
		const args = confirmArgs(b, second.transfer_id);
		const raced = await overlap({ actor: viewer, name: "confirm_settlement_transfer",
			args: confirmArgs(b, first.transfer_id) }, { actor: editor, name: "confirm_settlement_transfer", args });
		expect(raced.second.error?.message).toBe("stale");
		expect(await audit()).toBe("1|2|2|1|0|2");
		expect((await readBook(f, editor)).active_batch).toMatchObject({ status: "partial",
			remaining_transfers: [{ transfer_id: second.transfer_id, can_confirm: true }] });
		expect(await success(editor, "confirm_settlement_transfer", confirmArgs(result.parse(raced.first), second.transfer_id)))
			.toMatchObject({ status: "closed" });
	});

	it("serializes opening, confirmation, cancellation and reversal; lost replies replay one event each", async () => {
		const { owner, viewer } = f;
		await expense(f, { payer: viewer, shares: [[owner, 100]] });
		const args = openArgs(f, (await readPreview(f)).revision);
		const open = { actor: owner, name: "open_settlement_batch", args } as const;
		const raced = await overlap(open, { ...open, args: { ...args, p_request_id: crypto.randomUUID() } });
		expect(raced.second.error?.message).toBe("stale");
		expect(await success(owner, open.name, args)).toEqual(raced.first);
		const b = result.parse(raced.first);
		const id = z.uuid().parse((await readBook(f)).active_batch?.transfers[0]?.transfer_id);
		const receive = { actor: viewer, name: "confirm_settlement_transfer", args: confirmArgs(b, id) } as const;
		const paid = await overlap(receive, receive);
		expect(paid.second.error).toBeNull();
		expect(paid.second.data).toEqual(paid.first);
		expect(await audit()).toBe("1|1|1|1|0|2");
		const closed = result.parse(paid.first);
		expect(await success(viewer, receive.name, confirmArgs(closed, id))).toMatchObject({
			changed: false, status: "closed", batch_version: "2", revision: closed.revision,
		});
		const cancel = { actor: owner, name: "request_batch_cancel", args: cancelArgs(closed) } as const;
		const cancelled = await overlap(cancel, cancel);
		expect(cancelled.second.error).toBeNull();
		expect(cancelled.second.data).toEqual(cancelled.first);
		const ack = { actor: viewer, name: "ack_batch_reversal",
			args: { ...confirmArgs(result.parse(cancelled.first), id), p_reason: "returned" } } as const;
		const reversed = await overlap(ack, ack);
		expect(reversed.second.error).toBeNull();
		expect(reversed.second.data).toEqual(reversed.first);
		expect(await audit()).toBe("1|1|1|1|1|4");
		expect(await success(viewer, receive.name, receive.args)).toEqual(paid.first);
		expect((await viewer.client.rpc(ack.name, { ...ack.args, p_reason: "mistaken" })).error?.message)
			.toBe("idempotency_conflict");
		expect(await readBook(f)).toMatchObject({ pending: { share_count: 1 }, active_batch: null,
			batch_history: [{ status: "cancelled", batch_version: "4" }] });
	});

	it.each([true, false])("serializes confirmation against cancellation (confirmation first: %s)", async (payFirst) => {
		const { owner, viewer } = f;
		await expense(f, { payer: viewer, shares: [[owner, 100]] });
		const b = await openBatch(f);
		const pay = { actor: viewer, name: "confirm_settlement_transfer", args: confirmArgs(b, b.transfers[0].transfer_id) } as const;
		const cancel = { actor: owner, name: "request_batch_cancel", args: cancelArgs(b) } as const;
		const raced = await overlap(payFirst ? pay : cancel, payFirst ? cancel : pay);
		expect(raced.second.error?.message).toBe("stale");
		expect(raced.second.data).toBeNull();
		expect(await audit()).toBe(payFirst ? "1|1|1|1|0|2" : "1|1|1|0|0|2");
		expect(await readBook(f)).toMatchObject({ active_batch: null, pending: { share_count: payFirst ? 0 : 1 },
			batch_history: [{ status: payFirst ? "closed" : "cancelled" }] });
	});

	it("cannot allocate a share receipted while an owner was submitting the preview", async () => {
		const { owner, viewer } = f;
		const id = await expense(f, { payer: viewer, shares: [[owner, 100]] });
		const view = await readPreview(f);
		const raced = await overlap({ actor: viewer, name: "set_direct_receipt", args: {
			p_expense_id: id, p_user_id: owner.id, p_received: true, p_expected_revision: view.revision,
			p_request_id: crypto.randomUUID(),
		} }, { actor: owner, name: "open_settlement_batch", args: openArgs(f, view.revision) });
		expect(raced.second.error?.message).toBe("stale");
		expect(await readBook(f)).toMatchObject({ active_batch: null, batch_history: [], pending: { share_count: 0 } });
		expect(sql(`select count(*) from private.direct_receipt_events where expense_id='${id}'`)).toBe("1");
	});

	it.each(["interrupted command", "suppressed parent"])("%s rolls back both parents, receipt, event and revision; the key remains usable", async (fault) => {
		const { owner, editor, viewer } = f;
		const a = await expense(f, { payer: editor, shares: [[owner, 9]] });
		const b = await expense(f, { payer: viewer, shares: [[editor, 9]] });
		const opened = await openBatch(f);
		const initial = await readBook(f);
		const args = confirmArgs(opened, opened.transfers[0].transfer_id);
		const parents = async () => {
			const rows = await observations()<{ states: string }[]>`select string_agg(settlement_status,',' order by id) as states
				from public.expenses where id in (${a},${b})`;
			expect(rows).toHaveLength(1);
			return rows[0].states;
		};
		const failure = fault === "suppressed parent" ? {
			event: "update of settlement_status", table: "public.expenses", when: `old.id='${b}'`,
			action: "return null", error: "batch_parent_mismatch",
		} : {
			event: "insert", table: "private.settlement_commands", when: `new.request_id='${args.p_request_id}'`,
			action: "raise exception 'interrupted_batch_command'", error: "interrupted_batch_command",
		};
		expect(sql(`begin;
			create function pg_temp.stop_batch() returns trigger language plpgsql as $$
			begin ${failure.action}; end $$;
			create trigger stop_batch before ${failure.event} on ${failure.table}
				for each row when (${failure.when}) execute function pg_temp.stop_batch();
			set local role authenticated;
			set local request.jwt.claim.sub='${viewer.id}';
			do $$ begin
				perform public.confirm_settlement_transfer('${args.p_transfer_id}',1,'${args.p_request_id}');
				raise exception 'did_not_interrupt';
			exception when raise_exception then if sqlerrm<>'${failure.error}' then raise; end if; end $$;
			reset role;
			select count(*) from private.settlement_commands where request_id='${args.p_request_id}';
			drop trigger stop_batch on ${failure.table};
			commit;`)).toBe("0");
		expect(await parents()).toBe("unsplit,unsplit");
		expect(await audit()).toBe("1|2|1|0|0|1");
		expect(await readBook(f)).toEqual(initial);
		expect(await success(viewer, "confirm_settlement_transfer", args)).toMatchObject({ status: "closed" });
		expect(await parents()).toBe("settled,settled");
		expect(await audit()).toBe("1|2|1|1|0|2");
	});
});
