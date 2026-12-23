import { afterEach, beforeEach, expect, it } from "bun:test";
import { GlobalTripFixture, type GlobalTripActor, type ReadyGlobalTripFixture } from "./global_trip_test_support";
import { freshHistory } from "./settlement_end_to_end_history";
import {
	cancelArgs, confirmArgs, expense, openArgs, openBatch, readBook, readPreview, result, sql, success,
} from "./settlement_batch_support";

let fixture: GlobalTripFixture;
beforeEach(async () => {
	fixture = new GlobalTripFixture();
	await fixture.initialize();
}, 60_000);
afterEach(async () => {
	expect(await fixture.cleanup()).toBe(0);
}, 60_000);

it("three-actors: missing legacy and draft data block allocation without exposing private records", async () => {
	const amounts = await freshHistory(fixture.ready());
	expect(amounts).toEqual(["2281", "1581", "1581"]);
});

it("old-client-race: stopping new opens preserves reading, receipt, cancellation and reversal", async () => {
	const f = fixture.ready();
	const { viewer, owner, editor, trip } = f;
	await expense(f, { payer: viewer, shares: [[editor, 57]] });
	const batch = await openBatch(f);
	const transfer = batch.transfers[0].transfer_id;
	const ack = crypto.randomUUID();
	// Exercise the operator ACL and an interrupted final reversal in one rollback-only session.
	const output = sql(`begin;
		set local statement_timeout='3s';
		revoke execute on function public.open_settlement_batch(uuid,bigint,uuid,boolean) from authenticated;
		set local role authenticated;
		set local request.jwt.claim.sub='${viewer.id}';
		select public.trip_settlement_snapshot('${trip.id}')#>>'{active_batch,status}';
		select public.confirm_settlement_transfer('${transfer}',1,gen_random_uuid())->>'status';
		set local request.jwt.claim.sub='${owner.id}';
		select public.request_batch_cancel('${batch.batch_id}',2,gen_random_uuid())->>'status';
		reset role;
		create function pg_temp.interrupt_ack() returns trigger language plpgsql as $$
			begin raise exception 'interrupted_ack'; end $$;
		create trigger interrupt_ack before insert on private.settlement_commands
			for each row when (new.request_id='${ack}') execute function pg_temp.interrupt_ack();
		set local role authenticated;
		set local request.jwt.claim.sub='${viewer.id}';
		do $$ begin
			perform public.ack_batch_reversal('${transfer}',3,'${ack}','returned');
			raise exception 'missing_interruption';
		exception when raise_exception then if sqlerrm<>'interrupted_ack' then raise; end if; end $$;
		select public.trip_settlement_snapshot('${trip.id}')#>>'{active_batch,status}';
		reset role;
		drop trigger interrupt_ack on private.settlement_commands;
		set local role authenticated;
		select public.ack_batch_reversal('${transfer}',3,'${ack}','returned')->>'status';
		set local request.jwt.claim.sub='${owner.id}';
		select public.preview_trip_settlement('${trip.id}')->>'outstanding_minor';
		do $$ begin
			perform public.open_settlement_batch('${trip.id}',
				(public.preview_trip_settlement('${trip.id}')->>'revision')::bigint,gen_random_uuid(),false);
			raise exception 'opened_during_stop';
		exception when insufficient_privilege then
			if has_function_privilege(current_user,'public.open_settlement_batch(uuid,bigint,uuid,boolean)','execute')
				then raise; end if;
		end $$;
		rollback;`);
	expect(output.split("\n")).toEqual(["open", "closed", "cancelling", "cancelling", "cancelled", "57"]);
	expect((await readBook(f)).active_batch).toEqual(batch);
	expect(await success(owner, "request_batch_cancel", cancelArgs(batch))).toMatchObject({ status: "cancelled" });
	expect((await openBatch(f)).batch_id).not.toBe(batch.batch_id);
});

it("old-client-race: creator cannot close a viewer's receivable with a parent-only PATCH", async () => {
	const f = fixture.ready();
	const { owner, viewer, editor } = f;
	const id = await expense(f, { payer: viewer, shares: [[editor, 10000]] });
	const patch = await owner.client.from("expenses").update({ settlement_status: "settled" })
		.eq("id", id).select("settlement_status");
	const observed = await editor.client.from("expenses").select("settlement_status").eq("id", id).single();
	expect(observed.error).toBeNull();
	expect(observed.data).toEqual({ settlement_status: "unsplit" });
	expect(patch.error?.message).toBe("receipt_rpc_required");
	expect(patch.data).toBeNull();

	const preview = await readPreview(f);
	const confirm = {
		p_expense_id: id, p_user_id: editor.id, p_received: true,
		p_expected_revision: preview.revision, p_request_id: crypto.randomUUID(),
	};
	for (const actor of [owner, editor]) await denied(actor, "set_direct_receipt", confirm, "receipt_denied");
	const [receipt, old] = await Promise.all([
		replay(viewer, "set_direct_receipt", confirm),
		owner.client.from("expenses").update({ memo: JSON.stringify({ settledSplits: { [editor.id]: false } }) })
			.eq("id", id).select("id"),
	]);
	expect(old.error?.message).toBe("receipt_rpc_required");
	expect(receipt).toMatchObject({ changed: true, expense_id: id });
	await denied(owner, "open_settlement_batch", openArgs(f, preview.revision), "stale");
	expect(await readBook(f, editor)).toMatchObject({ active_batch: null, batch_history: [], pending: { share_count: 0 } });
	expect(await detail(f, id)).toMatchObject({ settlement_kind: "direct", settlement_status: "settled" });
	await replay(viewer, "set_direct_receipt", {
		...confirm, p_received: false, p_request_id: crypto.randomUUID(), p_expected_revision: (await readBook(f)).revision,
	});
	expect((await readPreview(f)).transfers).toEqual(preview.transfers);
});

type Args = Readonly<Record<string, unknown>>;
async function denied(actor: GlobalTripActor, name: string, args: Args, reason: string) {
	const reply = await actor.client.rpc(name, args);
	expect(reply.data).toBeNull();
	expect(reply.error?.message).toBe(reason);
}

async function replay(actor: GlobalTripActor, name: string, args: Args) {
	const initial = await success(actor, name, args);
	expect(await success(actor, name, args)).toEqual(initial);
	return initial;
}

function detail(f: ReadyGlobalTripFixture, id: string, actor = f.editor) {
	return success(actor, "trip_expense_detail", { p_trip_id: f.trip.id, p_expense_id: id });
}

// Paid, original burden and current net, always in A/B/C order (not UUID order).
type Account = readonly [number, number, number];
async function checkBook(f: ReadyGlobalTripFixture, actor: GlobalTripActor, rows: readonly Account[]) {
	const book = await readBook(f, actor);
	const total = rows.reduce((n, [paid]) => n + paid, 0);
	expect(book).toMatchObject({ complete: true, reasons: [],
		confirmed_total_minor: String(total), shared_total_minor: String(total) });
	expect(book.balances.reduce((n, row) => n + BigInt(row.net_minor), 0n)).toBe(0n);
	const accounts = new Map(book.balances.map(row => [row.user_id, row]));
	expect(book.balances).toHaveLength(3);
	expect([f.owner, f.viewer, f.editor].map(user => {
		const row = accounts.get(user.id);
		if (!row) throw new TypeError("missing_account");
		return [row.paid_minor, row.owed_minor, row.net_minor];
	})).toEqual(rows.map(row => row.map(String)));
	return book;
}

it("three-actors: direct undo, netting, viewer receipt, pending spend, closed history and unanimous reversal", async () => {
	const f = fixture.ready();
	const { owner: a, viewer: b, editor: c, trip } = f;
	const first = await expense(f, { payer: a, shares: [[a, 10000], [b, 10000], [c, 10000]] });
	const direct = (bn: number, cn: number) => checkBook(f, c, [
		[30000, 10000, -bn-cn], [0, 10000, bn], [0, 10000, cn],
	]);
	let book = await direct(-10000, -10000);
	for (const [debtor, received, bn, cn] of [
		[b, true, 0, -10000], [c, true, 0, 0], [c, false, 0, -10000], [b, false, -10000, -10000],
	] as const) {
		const args = { p_expense_id: first, p_user_id: debtor.id, p_received: received,
			p_expected_revision: book.revision, p_request_id: crypto.randomUUID() };
		const reply = await replay(a, "set_direct_receipt", args);
		book = await direct(bn, cn);
		expect(reply).toMatchObject({ changed: true, revision: book.revision, affected_ids: [first] });
		expect(await detail(f, first, b)).toMatchObject({
			settlement_status: bn + cn === 0 ? "settled" : "unsplit",
			shares: expect.arrayContaining([expect.objectContaining({
				user_id: debtor.id, amount_minor: "10000", is_settled: received,
				settled_at: received ? expect.any(String) : null,
			})]),
		});
	}
	const second = await expense(f, { payer: b, shares: [[b, 10000], [c, 35000]] });
	const ids = [first, second].sort();
	const before = await checkBook(f, b, [[30000, 10000, 20000], [45000, 20000, 25000], [0, 45000, -45000]]);
	const preview = await readPreview(f);
	const route = (to: GlobalTripActor, amount: number) =>
		({ from_user_id: c.id, to_user_id: to.id, amount_minor: String(amount) });
	expect(preview.transfers).toEqual([route(b, 25000), route(a, 20000)]);
	expect(preview.expense_ids).toEqual(ids);
	// C's private write must neither stale A's proposal nor appear in B's batch.
	const own = await readBook(f, c);
	const personal = await replay(c, "save_private_expense", {
		p_trip_id: trip.id, p_title: "debtor-only", p_original_amount_minor: "9876",
		p_original_currency: "KRW", p_fx_to_base: "1", p_expense_date: "2026-09-01",
		p_expected_revision: own.revision, p_expected_viewer_revision: own.viewer_revision,
		p_request_id: crypto.randomUUID(),
	});
	expect(personal).toMatchObject({ changed: true, revision: preview.revision });
	expect(await readBook(f, b)).toEqual(before);
	const open = { ...openArgs(f, preview.revision), p_confirm_zero_net: false };
	await denied(b, "open_settlement_batch", open, "trip_owner_required");
	const opened = result.parse(await replay(a, "open_settlement_batch", open));
	expect(opened).toMatchObject({ status: "open", batch_version: "1", affected_ids: ids, request_id: open.p_request_id });
	const active = (await readBook(f, b)).active_batch;
	if (!active) throw new TypeError("missing_batch");
	expect(active.remaining_transfers.map(t => t.can_confirm)).toEqual([true, false]);
	expect(active).toMatchObject({ batch_id: opened.batch_id, outstanding_minor: "55000", can_cancel: false });
	const [toB, toA] = active.transfers;
	await denied(b, "trip_expense_page", { p_trip_id: trip.id, p_revision: before.revision,
		p_viewer_revision: before.viewer_revision }, "stale");
	const receive = confirmArgs(opened, toB.transfer_id);
	for (const actor of [a, c]) await denied(actor, "confirm_settlement_transfer", receive, "transfer_denied");
	const one = result.parse(await replay(b, "confirm_settlement_transfer", receive));
	expect(one).toMatchObject({ status: "partial", batch_version: "2", transfer_id: toB.transfer_id });
	await denied(b, "confirm_settlement_transfer", { ...receive, p_expected_batch_version: "2" }, "idempotency_conflict");
	await denied(a, "confirm_settlement_transfer", confirmArgs(opened, toA.transfer_id), "stale");
	const added = await expense(f, { payer: a, shares: [[b, 3000]] });
	const after = (actor: GlobalTripActor, an: number, bn: number) => checkBook(f, actor, [
		[33000, 10000, an], [45000, 23000, bn], [0, 45000, -an-bn],
	]);
	const partial = await after(a, 20000, 0);
	expect(partial.pending).toMatchObject({ expense_ids: [added], outstanding_minor: "3000" });
	expect(partial.active_batch).toMatchObject({ status: "partial", expense_ids: ids,
		remaining_transfers: [{ ...route(a, 20000), transfer_id: toA.transfer_id, can_confirm: true }] });
	expect(await detail(f, added, a)).toMatchObject({ waiting: true, can_confirm_direct_receipt: false });
	const close = confirmArgs(one, toA.transfer_id);
	const done = result.parse(await replay(a, "confirm_settlement_transfer", close));
	expect(done).toMatchObject({ status: "closed", batch_version: "3", affected_ids: ids });
	const closed = await after(c, 3000, -3000);
	expect(closed.active_batch).toBeNull();
	expect(closed.batch_history).toMatchObject([{ status: "closed", remaining_transfers: [],
		transfers: [{ received_by: b.id }, { received_by: a.id }] }]);
	for (const id of ids) expect(await detail(f, id)).toMatchObject({
		settlement_kind: "batch", settlement_status: "settled", batch_id: opened.batch_id, legacy_closed: false,
	});
	await denied(c, "request_batch_cancel", cancelArgs(done), "trip_owner_required");
	const stop = result.parse(await replay(a, "request_batch_cancel", cancelArgs(done)));
	expect(stop).toMatchObject({ status: "cancelling", batch_version: "4" });
	const ack = { ...confirmArgs(stop, toB.transfer_id), p_reason: "returned" };
	await denied(a, "ack_batch_reversal", ack, "transfer_denied");
	await denied(b, "ack_batch_reversal", { ...ack, p_reason: "unknown" }, "invalid_reversal");
	const half = result.parse(await replay(b, "ack_batch_reversal", ack));
	expect(half).toMatchObject({ status: "cancelling", batch_version: "5" });
	const frozen = await after(a, 0, 0);
	expect(frozen.active_batch).toMatchObject({ remaining_transfers: [],
		transfers: [{ reversed_by: b.id, can_reverse: false }, { can_reverse: true }] });
	expect(frozen.pending.expense_ids).toEqual([added]);
	await denied(a, "preview_trip_settlement", { p_trip_id: trip.id }, "batch_active");
	const last = { ...confirmArgs(half, toA.transfer_id), p_reason: "mistaken" };
	expect(await replay(a, "ack_batch_reversal", last)).toMatchObject({ status: "cancelled", batch_version: "6" });
	const released = await after(b, 23000, 22000);
	expect(released.active_batch).toBeNull();
	expect(released.batch_history).toMatchObject([{ status: "cancelled", transfers: [
		{ reversed_by: b.id, reversal_reason: "returned" }, { reversed_by: a.id, reversal_reason: "mistaken" },
	] }]);
	expect((await readPreview(f)).transfers).toEqual([route(a, 23000), route(b, 22000)]);
	const next = result.parse(await replay(a, "open_settlement_batch", openArgs(f, released.revision)));
	expect(next.batch_id).not.toBe(opened.batch_id);
	expect(next.affected_ids).toEqual([...ids, added].sort());
	expect(await success(b, "confirm_settlement_transfer", receive)).toEqual(one);
	const publicRead = await success(b, "trip_settlement_snapshot", { p_trip_id: trip.id });
	expect(publicRead).toMatchObject({ visible_count: 3, public_count: 3, shared_total_minor: "78000" });
	expect(JSON.stringify(publicRead)).not.toContain("debtor-only");
	expect(await success(c, "trip_settlement_snapshot", { p_trip_id: trip.id }))
		.toMatchObject({ visible_count: 4, public_count: 3, shared_total_minor: "78000" });
	expect(await readBook(f, c)).toMatchObject({ active_batch: { status: "open", batch_id: next.batch_id },
		batch_history: [{ status: "cancelled", batch_id: opened.batch_id }] });
	expect(sql(`select (select count(*) from private.direct_receipt_events where expense_id='${first}'),
		(select count(*) from private.settlement_events where batch_id='${opened.batch_id}'),
		(select count(*) from public.expense_participants where expense_id in ('${first}','${second}')
			and (is_settled or settled_at is not null))`)).toBe("4|6|0");
});
