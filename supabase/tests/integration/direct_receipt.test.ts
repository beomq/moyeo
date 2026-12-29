import { afterEach, beforeEach, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture, runLocalSql } from "./global_trip_test_support";

let fixture: GlobalTripFixture;
beforeEach(async () => {
	fixture = new GlobalTripFixture();
	await fixture.initialize();
}, 60_000);
afterEach(async () => {
	expect(await fixture.cleanup()).toBe(0);
}, 60_000);

const date = "2026-09-01";
const memo = JSON.stringify({ memo: "점심", other: { preserved: true } });
async function createExpense(overrides: Record<string, unknown> = {}) {
	const { owner, viewer, editor, trip } = fixture.ready();
	const result = await owner.client.rpc("create_expense_v2", {
		p_trip_id: trip.id, p_schedule_id: null, p_place_id: null, p_title: "lunch",
		p_original_amount_minor: 20000, p_original_currency: "KRW", p_base_amount_minor: 20000,
		p_fx_to_base: 1, p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null,
		p_rate_date: null, p_fetched_at: null, p_paid_by: viewer.id, p_expense_date: date,
		p_memo: memo, p_usage_type: "shared", p_participant_ids: [viewer.id, editor.id],
		p_participant_amounts_minor: [10000, 10000], p_idempotency_key: crypto.randomUUID(), ...overrides,
	});
	expect(result.error).toBeNull();
	return z.uuid().parse(result.data);
}

async function snapshot() {
	const { owner, trip } = fixture.ready();
	const result = await owner.client.rpc("trip_settlement_snapshot", { p_trip_id: trip.id });
	expect(result.error).toBeNull();
	return z.object({
		revision: z.string(), viewer_revision: z.string(), complete: z.boolean(),
		shared_total_minor: z.string(), balances: z.array(z.object({
			user_id: z.uuid(), paid_minor: z.string(), owed_minor: z.string(), net_minor: z.string(),
		})),
	}).parse(result.data);
}

async function detail(id: string) {
	const { editor, trip } = fixture.ready();
	const result = await editor.client.rpc("trip_expense_detail", { p_trip_id: trip.id, p_expense_id: id });
	expect(result.error).toBeNull();
	return z.looseObject({ memo: z.string(), settlement_status: z.string() }).parse(result.data);
}

async function receipt(id: string, received = true) {
	return {
		p_expense_id: id, p_user_id: fixture.ready().editor.id, p_received: received,
		p_expected_revision: (await snapshot()).revision, p_request_id: crypto.randomUUID(),
	};
}

it("rollback-receipt: REST cannot invent a closure, flag, timestamp or memo", async () => {
	const { owner, editor } = fixture.ready();
	const id = await createExpense();
	const before = await detail(id);
	const parent = await owner.client.from("expenses").update({ settlement_status: "settled" }).eq("id", id).select("id");
	const flag = await owner.client.from("expense_participants").update({ is_settled: true })
		.eq("expense_id", id).eq("user_id", editor.id).select("id");
	const stamp = await owner.client.from("expense_participants").update({ settled_at: new Date().toISOString() })
		.eq("expense_id", id).eq("user_id", editor.id).select("id");
	const forged = await owner.client.from("expenses").update({
		memo: JSON.stringify({ settledSplits: { [editor.id]: true } }),
	}).eq("id", id).select("id");
	expect([parent, flag, stamp, forged].map((r) => r.data?.length ?? 0)).toEqual([0, 0, 0, 0]);
	expect(await detail(id)).toEqual(before);
});

it("new REST writes cannot record a third-party receipt or redirect a payer; erasure still cleans unprotected data", async () => {
	const { trip, viewer, owner, editor, admin } = fixture.ready();
	const row = { id: crypto.randomUUID(), trip_id: trip.id, title: "legacy", total_amount: 1, currency: "KRW",
		fx_rate: 1, paid_by: viewer.id, expense_date: date, created_by: owner.id, usage_type: "shared", memo };
	for (const patch of [{ settlement_status: "settled" }, { memo: JSON.stringify({ settledSplits: { [editor.id]: true } }) }]) {
		const inserted = await owner.client.from("expenses").insert({ ...row, ...patch });
		expect(inserted.error?.message).toBe("receipt_rpc_required");
	}
	expect((await owner.client.from("expenses").insert(row)).error).toBeNull();
	const participant = { expense_id: row.id, user_id: editor.id, amount: 1 };
	const forged = await owner.client.from("expense_participants").insert({ ...participant, is_settled: true });
	expect(forged.error?.message).toBe("receipt_rpc_required");
	expect((await owner.client.from("expense_participants").insert(participant)).error).toBeNull();
	expect((await owner.client.from("expenses").update({ paid_by: owner.id }).eq("id", row.id)).error).not.toBeNull();
	expect((await detail(row.id)).paid_by).toBe(viewer.id);
	const erasure = await admin.rpc("reconcile_account_erasure_expenses", { p_subject_id: viewer.id });
	expect(erasure.error).toBeNull();
	expect(await detail(row.id)).toMatchObject({ paid_by: owner.id, settlement_kind: "review" });
});

it("receive-undo: only the viewer payer changes net, exactly once", async () => {
	const { viewer, editor } = fixture.ready();
	const id = await createExpense();
	const before = await snapshot();
	expect(before.balances).toContainEqual({ user_id: editor.id, paid_minor: "0", owed_minor: "10000", net_minor: "-10000" });
	expect(before.balances).toContainEqual({ user_id: viewer.id, paid_minor: "20000", owed_minor: "10000", net_minor: "10000" });
	const args = await receipt(id);
	const [first, retry] = await Promise.all([1, 2].map(() => viewer.client.rpc("set_direct_receipt", args)));
	expect(first.error).toBeNull();
	expect(retry.error).toBeNull();
	expect(retry.data).toEqual(first.data);
	const after = await snapshot();
	expect(first.data).toMatchObject({ changed: true, revision: after.revision, expense_id: id });
	expect(after.shared_total_minor).toEqual("20000");
	expect(after.balances).toEqual(before.balances.map((b) => ({ ...b, net_minor: "0" })));
	const paid = await detail(id);
	expect(paid).toMatchObject({ settlement_status: "settled", settlement_kind: "direct" });
	expect(JSON.parse(paid.memo)).toEqual({ ...JSON.parse(memo), settledSplits: { [editor.id]: true } });
	const undo = await viewer.client.rpc("set_direct_receipt", await receipt(id, false));
	expect(undo.error).toBeNull();
	expect((await snapshot()).balances).toEqual(before.balances);
	const reopened = await detail(id);
	expect(reopened).toMatchObject({ settlement_status: "unsplit", settlement_kind: "open",
		shares: expect.arrayContaining([{ user_id: editor.id, amount_minor: "10000", is_settled: false, settled_at: null }]) });
	expect(JSON.parse(reopened.memo)).toEqual({ ...JSON.parse(memo), settledSplits: { [editor.id]: false } });
	const audit = runLocalSql(`select string_agg(received::text,',' order by event_id)
		from private.direct_receipt_events where expense_id='${id}' and actor_id='${viewer.id}' and user_id='${editor.id}'`);
	expect(audit).toEqual({ succeeded: true, output: "true,false" });
});

async function command(id: string, name: string, data: Record<string, unknown> = {}) {
	const v = await snapshot();
	return {
		p_trip_id: fixture.ready().trip.id, p_expense_id: id, p_command: name, p_data: data,
		p_expected_revision: v.revision, p_expected_viewer_revision: v.viewer_revision, p_request_id: crypto.randomUUID(),
	};
}

it("rollback-receipt: rejects delegated, lost, stale, mixed, missing and conflicting authority", async () => {
	const { owner, viewer, editor, outsider, admin, anonymous, trip, outsiderTrip } = fixture.ready();
	const id = await createExpense();
	const args = await receipt(id);
	const before = await detail(id);
	for (const client of [owner.client, editor.client, outsider.client, anonymous, admin]) {
		for (const value of [true, false]) {
			const r = await client.rpc("set_direct_receipt", { ...args, p_received: value });
			expect(r.error?.code).toBe(client === anonymous || client === admin ? "42501" : "P0001");
		}
	}
	for (const user of [owner.id, viewer.id, outsider.id, null]) {
		const r = await viewer.client.rpc("set_direct_receipt", { ...args, p_user_id: user });
		expect(r.error?.message).toBe("receipt_denied");
	}
	const edit = await command(id, "edit", { title: "forged" });
	expect((await viewer.client.rpc("save_expense_change", edit)).error?.message).toBe("expense_update_denied");
	expect((await owner.client.rpc("save_expense_change", { ...edit, p_trip_id: outsiderTrip.id })).error).not.toBeNull();
	for (const client of [viewer.client, editor.client]) {
		const r = await client.from("expenses").update({ title: "forged" }).eq("id", id).select("id");
		expect(r.data).toEqual([]);
	}
	expect(await detail(id)).toEqual(before);
	expect((await viewer.client.rpc("set_direct_receipt", args)).error).toBeNull();
	const paid = await detail(id);
	for (const client of [owner.client, editor.client]) {
		expect((await client.rpc("set_direct_receipt", await receipt(id, false))).error?.message).toBe("receipt_denied");
		const reset = await client.from("expense_participants").update({ is_settled: false, settled_at: null })
			.eq("expense_id", id).eq("user_id", editor.id).select("id");
		expect(reset.data?.length ?? 0).toBe(0);
	}
	const conflict = await viewer.client.rpc("set_direct_receipt", { ...args, p_received: false });
	expect(conflict.error?.message).toBe("idempotency_conflict");
	const stale = await viewer.client.rpc("set_direct_receipt", { ...args, p_received: false, p_request_id: crypto.randomUUID() });
	expect(stale.error?.message).toBe("stale");
	const left = await viewer.client.from("trip_members").delete().eq("trip_id", trip.id).eq("user_id", viewer.id).select("id");
	expect(left.data).toHaveLength(1);
	expect((await viewer.client.rpc("set_direct_receipt", args)).error?.message).toBe("receipt_denied");
	expect(await detail(id)).toEqual(paid);
});

it("rollback-receipt: failing the final event rolls back the share, memo, revision and command key", async () => {
	const { viewer, editor } = fixture.ready();
	const id = await createExpense();
	const before = await detail(id);
	const initial = await snapshot();
	const args = await receipt(id);
	const failure = runLocalSql(`begin;
		create function pg_temp.reject_event() returns trigger language plpgsql as $$
		begin raise exception 'event_interrupted'; end $$;
		create trigger reject_event before insert on private.direct_receipt_events
			for each row execute function pg_temp.reject_event();
		set local role authenticated;
		set local request.jwt.claim.sub='${viewer.id}';
		do $$ begin
			perform public.set_direct_receipt('${id}','${editor.id}',true,${initial.revision},'${args.p_request_id}');
			raise exception 'failure_not_exercised';
		exception when raise_exception then if sqlerrm<>'event_interrupted' then raise; end if; end $$;
		reset role;
		select count(*) from private.settlement_commands where request_id='${args.p_request_id}';
		rollback;`);
	expect(failure).toEqual({ succeeded: true, output: "0" });
	expect(await detail(id)).toEqual(before);
	expect(await snapshot()).toEqual(initial);
	expect((await viewer.client.rpc("set_direct_receipt", args)).error).toBeNull();
});

it("partial receipt locks v2 replacement, deletion, currency conversion and child rewrites", async () => {
	const { owner, editor, viewer, trip } = fixture.ready();
	const id = await createExpense({ p_participant_ids: [editor.id, owner.id], p_participant_amounts_minor: [8000, 12000] });
	expect((await viewer.client.rpc("set_direct_receipt", await receipt(id))).error).toBeNull();
	const paid = await detail(id);
	expect(paid.settlement_status).toBe("unsplit");
	expect((await owner.client.from("expenses").delete().eq("id", id)).error?.message).toBe("expense_locked");
	expect((await owner.client.from("expense_participants").delete().eq("expense_id", id)).error).not.toBeNull();
	expect((await owner.client.rpc("save_expense_change", await command(id, "delete"))).error?.message).toBe("expense_locked");
	const old = await owner.client.rpc("update_expense_v2_amounts", {
		p_expense_id: id, p_original_amount_minor: 20000, p_original_currency: "KRW", p_base_amount_minor: 20000,
		p_fx_to_base: 1, p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null, p_rate_date: null,
		p_fetched_at: null, p_participant_ids: [owner.id], p_participant_amounts_minor: [20000],
	});
	expect(old.error?.message).toBe("expense_locked");
	const preview = await owner.client.rpc("preview_trip_base_currency_change", {
		p_trip_id: trip.id, p_new_base_currency: "USD", p_rates: { KRW: { fx_to_new_base: 0.001,
			fx_kind: "manual_actual", provider: null, quoted_at: null, rate_date: null, fetched_at: null } },
	});
	expect(preview.error).toBeNull();
	const applied = await owner.client.rpc("apply_trip_base_currency_change", { p_review_id: preview.data });
	expect(applied.error?.message).toBe("expense_locked");
	expect(await detail(id)).toEqual(paid);
});

it("review attaches exact original IDs, rejects replacement, separates reporter and payer closure decisions", async () => {
	const { owner, viewer, editor, trip } = fixture.ready();
	const id = crypto.randomUUID();
	const legacy = await owner.client.rpc("create_expense_with_participants", {
		p_trip_id: trip.id, p_schedule_id: null, p_title: id, p_total_amount: 20000, p_currency: "KRW",
		p_fx_rate: 1, p_paid_by: viewer.id, p_expense_date: date, p_memo: memo, p_usage_type: "shared",
		p_participants: [{ user_id: editor.id, amount: 20000, is_settled: false }],
	});
	expect(legacy.error).toBeNull();
	const expense = z.uuid().parse(legacy.data);
	const historical = runLocalSql(`begin; lock table public.expenses in access exclusive mode;
		alter table public.expenses disable trigger receipt_parent_guard;
		update public.expenses set settlement_status='settled' where id='${expense}' returning id;
		alter table public.expenses enable trigger receipt_parent_guard; commit;`);
	expect(historical).toEqual({ succeeded: true, output: expense });
	const before = await detail(expense);
	const review = async (decision: string, data = {}) => ({
		p_trip_id: trip.id, p_expense_id: expense, p_decision: decision, p_data: data,
		p_expected_revision: (await snapshot()).revision, p_request_id: crypto.randomUUID(),
	});
	const quote = { original_currency: "KRW", original_amount_minor: "20000", base_amount_minor: "20000",
		fx_to_base: "1", fx_kind: "same_currency", shares: { [editor.id]: "20000" } };
	const bad = await review("ledger", { ...quote, shares: { [owner.id]: "20000" } });
	expect((await owner.client.rpc("review_expense", bad)).error?.message).toBe("legacy_mismatch");
	expect((await viewer.client.rpc("review_expense", await review("ledger", quote))).error?.message).toBe("review_denied");
	expect(await detail(expense)).toEqual(before);
	expect((await owner.client.rpc("review_expense", await review("ledger", quote))).error).toBeNull();
	expect((await detail(expense)).expense_participants).toEqual(before.expense_participants);
	expect((await snapshot()).complete).toBeFalse();
	expect((await owner.client.rpc("review_expense", await review("keep_closed"))).error?.message).toBe("review_denied");
	expect((await viewer.client.rpc("review_expense", await review("keep_closed"))).error).toBeNull();
	expect(await detail(expense)).toMatchObject({ legacy_closed: true, expense_participants: before.expense_participants });
	expect((await snapshot()).balances.every((b) => b.net_minor === "0")).toBeTrue();
	expect((await viewer.client.rpc("review_expense", await review("reopen"))).error).toBeNull();
	expect((await snapshot()).balances.find((b) => b.user_id === editor.id)?.net_minor).toBe("-20000");
});

it("editor split keeps manual provenance, rejects mismatched sums, no-op preserves IDs and version", async () => {
	const { editor, viewer, owner } = fixture.ready();
	const id = await createExpense({ p_original_amount_minor: 1000, p_original_currency: "USD",
		p_fx_kind: "manual_actual", p_fx_to_base: 2000 });
	const initial = await detail(id);
	const split = await command(id, "split", { shares: { [editor.id]: "20000" } });
	const { outsider } = fixture.ready();
	expect((await outsider.client.rpc("save_expense_change", split)).error?.message).toBe("trip_not_found");
	expect((await viewer.client.rpc("save_expense_change", split)).error?.message).toBe("expense_update_denied");
	const direct = await editor.client.from("expenses").update({ title: "other" }).eq("id", id).select("id");
	expect(direct.error).toBeNull();
	expect(direct.data).toEqual([]);
	expect(await detail(id)).toEqual(initial);
	expect((await editor.client.rpc("save_expense_change", split)).error).toBeNull();
	const after = await detail(id);
	expect(after.ledger).toEqual(initial.ledger);
	expect(after.shares).toEqual([{ user_id: editor.id, amount_minor: "20000", is_settled: false, settled_at: null }]);
	const unchanged = await snapshot();
	const same = await command(id, "split", split.p_data);
	const noop = await editor.client.rpc("save_expense_change", same);
	expect(noop.error).toBeNull();
	expect(noop.data).toMatchObject({ changed: false, revision: unchanged.revision });
	for (const share of ["19999", "20000.1", "-1", null, 20000]) {
		const bad = await command(id, "split", { shares: { [viewer.id]: share } });
		expect((await owner.client.rpc("save_expense_change", bad)).error).not.toBeNull();
	}
	expect(await detail(id)).toEqual(after);
	expect(await snapshot()).toEqual(unchanged);
	const migrated = await editor.client.rpc("update_expense_v2_amounts", {
		p_expense_id: id, p_original_amount_minor: 1000, p_original_currency: "USD", p_base_amount_minor: 20000,
		p_fx_to_base: 2000, p_fx_kind: "manual_actual", p_provider: null, p_quoted_at: null, p_rate_date: null,
		p_fetched_at: null, p_participant_ids: [viewer.id, editor.id], p_participant_amounts_minor: [10000, 10000],
	});
	expect(migrated.error).toBeNull();
	expect((await detail(id)).ledger).toEqual(initial.ledger);
	const amounts = await command(id, "amounts", { original_amount_minor: "1025", original_currency: "USD",
		base_amount_minor: "13330", fx_kind: "manual_actual", fx_to_base: "1300.5", shares: { [editor.id]: "13330" } });
	expect((await editor.client.rpc("save_expense_change", amounts)).error).toBeNull();
	expect(await detail(id)).toMatchObject({ amount_base: 13330, total_amount: 10.25, ledger: {
		confirmed_by: editor.id, base_amount_minor: "13330", original_amount_minor: "1025" } });
});

it("private rounded money, visibility rollback and delete replay are atomic", async () => {
	const { owner, viewer, editor, trip } = fixture.ready();
	const id = await createExpense();
	const before = await detail(id);
	const invalid = await command(id, "edit", { title: "changed", visibility: "private",
		usage_type: "individual", memo: { memo: "changed" } });
	expect((await owner.client.rpc("save_expense_change", invalid)).error?.message).toBe("private_expense_invariant");
	expect(await detail(id)).toEqual(before);
	const v = await snapshot();
	const input = { p_trip_id: trip.id, p_title: "private", p_original_amount_minor: "1025", p_original_currency: "USD",
		p_fx_to_base: "1300.5", p_expense_date: date, p_expected_revision: v.revision,
		p_expected_viewer_revision: v.viewer_revision, p_request_id: crypto.randomUUID(), p_memo: { keep: true } };
	expect((await viewer.client.rpc("save_private_expense", input)).error?.message).toBe("expense_update_denied");
	for (const rate of [null, "0", "-1", "1.0000000000001", "NaN"]) {
		expect((await owner.client.rpc("save_private_expense", { ...input, p_fx_to_base: rate })).error).not.toBeNull();
	}
	const saved = await owner.client.rpc("save_private_expense", input);
	expect(saved.error).toBeNull();
	const privateId = z.object({ expense_id: z.uuid() }).parse(saved.data).expense_id;
	expect((await owner.client.rpc("save_private_expense", input)).data).toEqual(saved.data);
	const args = { p_trip_id: trip.id, p_expense_id: privateId };
	const read = await owner.client.rpc("trip_expense_detail", args);
	expect(read.data).toMatchObject({ visibility: "private", paid_by: owner.id, amount_base: 13330,
		fx_rate: 1300.5, total_amount: 10.25, ledger: null, expense_participants: [] });
	expect((await editor.client.rpc("trip_expense_detail", args)).error?.message).toBe("expense_not_found");
	expect((await snapshot()).revision).toEqual(v.revision);
	const split = await command(privateId, "split", { shares: { [editor.id]: "13330" } });
	expect((await editor.client.rpc("save_expense_change", split)).error?.message).toBe("expense_update_denied");
	const direct = await editor.client.from("expenses").update({ title: "other" }).eq("id", privateId).select("id");
	expect(direct.error).toBeNull();
	expect(direct.data).toEqual([]);
	expect((await owner.client.rpc("trip_expense_detail", args)).data).toEqual(read.data);
	const rawAmount = await owner.client.from("expenses").update({ total_amount: 10.26 }).eq("id", privateId);
	expect(rawAmount.error).not.toBeNull();
	const stale = await owner.client.rpc("save_private_expense", { ...input, ...args, p_request_id: crypto.randomUUID() });
	expect(stale.error?.message).toBe("stale");
	const publish = await command(privateId, "edit", { title: "visible", visibility: "trip", memo: { memo: "new" } });
	expect((await owner.client.rpc("save_expense_change", publish)).error).toBeNull();
	const published = await detail(privateId);
	expect(published).toMatchObject({ title: "visible", visibility: "trip", amount_base: 13330, usage_type: "individual" });
	expect(JSON.parse(published.memo)).toEqual({ keep: true, memo: "new" });
	const remove = await command(privateId, "delete");
	const deleted = await owner.client.rpc("save_expense_change", remove);
	expect(deleted.error).toBeNull();
	expect((await owner.client.rpc("save_expense_change", remove)).data).toEqual(deleted.data);
	expect((await owner.client.rpc("trip_expense_detail", args)).error?.message).toBe("expense_not_found");
});

it("missing minors, zero shares, missing target and batch allocation cannot be received", async () => {
	const { viewer, editor } = fixture.ready();
	const id = await createExpense({ p_participant_amounts_minor: [20000, 0] });
	expect((await detail(id)).settlement_kind).toBe("not_required");
	for (const target of [id, crypto.randomUUID()]) {
		expect((await viewer.client.rpc("set_direct_receipt", await receipt(target))).error?.message).toBe("receipt_denied");
	}
	const open = await createExpense();
	expect(runLocalSql(`insert into private.settlement_expense_locks values('${open}',gen_random_uuid(),false)`).succeeded).toBeTrue();
	expect((await viewer.client.rpc("set_direct_receipt", await receipt(open))).error?.message).toBe("expense_locked");
	const missing = runLocalSql(`delete from private.settlement_expense_locks where expense_id='${open}';
		delete from public.expense_participant_minor where expense_participant_id in
		(select id from public.expense_participants where expense_id='${open}' and user_id='${editor.id}') returning 1`);
	expect(missing).toEqual({ succeeded: true, output: "1" });
	const before = await detail(open);
	expect(before.reasons).toContain("missing_minor");
	expect((await viewer.client.rpc("set_direct_receipt", await receipt(open))).error?.message).toBe("receipt_denied");
	expect(await detail(open)).toEqual(before);
});

it("RLS is active under real RPC owners; clients cannot call internal writers", async () => {
	const actual = runLocalSql(`select count(*) from pg_proc p join pg_roles r on p.proowner=r.oid
		where p.pronamespace='public'::regnamespace and p.proname in
		('set_direct_receipt','save_private_expense','review_expense','save_expense_change')
		and p.prosecdef and not r.rolcanlogin and not r.rolinherit and not r.rolbypassrls and not r.rolsuper
		and not has_function_privilege('service_role',p.oid,'execute')
		and not has_function_privilege('anon',p.oid,'execute') and has_function_privilege('authenticated',p.oid,'execute');
		select count(*) from pg_proc where pronamespace='private'::regnamespace and proname in
		('lock_settlement','settlement_command','review_closure','attach_expense_ledger','change_expense_amounts')
		and (has_function_privilege('authenticated',oid,'execute') or has_function_privilege('service_role',oid,'execute'));
		${["receipt_writer_20261221", "expense_editor_20261221", "settlement_command_20261221"].map((role) => `
			set role ${role};
			select bool_and(row_security_active(name)) from unnest(array['public.trips','public.trip_members',
			'public.expenses','public.expense_participants','public.expense_currency_ledger','public.expense_participant_minor']) name;
			reset role;`).join("")}`);
	expect(actual).toEqual({ succeeded: true, output: "4\n0\nt\nt\nt" });
});

it.each(["viewer", "editor"] as const)("departed %s: preserve debt across command and REST deletes until rejoin", async (role) => {
	const { owner, editor, trip, admin } = fixture.ready();
	const member = fixture.ready()[role];
	const first = await createExpense();
	const second = await createExpense();
	const left = await member.client.from("trip_members").delete().eq("trip_id", trip.id).eq("user_id", member.id).select("id");
	expect(left.data).toHaveLength(1);
	const before = await snapshot();
	expect(before.complete).toBeFalse();
	expect(before.balances.find((b) => b.user_id === editor.id)?.net_minor).toBe("-20000");
	const args = await command(first, "delete");
	const stored = () => {
		const result = runLocalSql(`select count(distinct e.id),count(p.id),
			sum(p.amount) filter(where p.user_id='${editor.id}'),
			sum(m.amount_minor) filter(where p.user_id='${editor.id}'),
			sum(m.amount_minor),
			(select count(*) from private.settlement_commands where request_id='${args.p_request_id}')
			from public.expenses e join public.expense_participants p on p.expense_id=e.id
			join public.expense_participant_minor m on m.expense_participant_id=p.id
			where e.id in ('${first}','${second}')`);
		expect(result.succeeded).toBeTrue();
		return result.output;
	};
	const intact = "2|4|20000.0000|20000|40000|0";
	expect(stored()).toBe(intact);
	const rpc = await owner.client.rpc("save_expense_change", args);
	const afterRpc = [stored(), await snapshot()];
	const rest = await owner.client.from("expenses").delete().eq("id", second).select("id");
	const afterRest = [stored(), await snapshot()];
	expect([rpc.error?.message, rest.error?.message, afterRpc[0], afterRest[0]]).toEqual([
		"expense_locked", "expense_locked", intact, intact,
	]);
	expect(rpc.data).toBeNull();
	expect(rest.data).toBeNull();
	expect(afterRpc[1]).toEqual(before);
	expect(afterRest[1]).toEqual(before);
	const edit = await command(first, "edit", { title: "relabel", usage_type: "individual", visibility: "private" });
	expect((await owner.client.rpc("save_expense_change", edit)).error?.message).toBe("expense_locked");
	const relabel = await owner.client.from("expenses").update({ usage_type: "individual" }).eq("id", second);
	expect(relabel.error?.message).toBe("expense_locked");
	expect(await snapshot()).toEqual(before);
	const joined = await admin.from("trip_members").insert({
		trip_id: trip.id, user_id: member.id, status: "accepted", role, joined_at: new Date().toISOString(),
	});
	expect(joined.error).toBeNull();
	expect((await snapshot()).complete).toBeTrue();
	expect((await owner.client.rpc("save_expense_change", args)).error?.message).toBe("stale");
	const fresh = { ...await command(first, "delete"), p_request_id: args.p_request_id };
	const removed = await owner.client.rpc("save_expense_change", fresh);
	expect(removed.error).toBeNull();
	expect(removed.data).toMatchObject({ changed: true, expense_id: first });
	expect((await owner.client.from("expenses").delete().eq("id", second).select("id")).data).toEqual([{ id: second }]);
	expect(stored()).toBe("0|0||||1");
});

it("departure excludes verified zero, nonshared, private and deposit rows from the debt lock", async () => {
	const { owner, editor, trip } = fixture.ready();
	const ids = [
		await createExpense({ p_participant_amounts_minor: [20000, 0] }),
		await createExpense({ p_usage_type: "individual" }),
		await createExpense({ p_memo: '{"paymentType":"common"}' }),
		await createExpense({ p_memo: '{"isDeposit":true}' }),
		await createExpense({ p_memo: '{"paymentType":"private"}' }),
	];
	const hidden = await owner.client.from("expenses").insert({
		trip_id: trip.id, title: "hidden", total_amount: 1, currency: "KRW", fx_rate: 1, paid_by: owner.id,
		expense_date: date, created_by: owner.id, usage_type: "individual", visibility: "private", memo: "{}",
	}).select("id").single();
	expect(hidden.error).toBeNull();
	ids.push(z.uuid().parse(hidden.data?.id));
	expect((await editor.client.from("trip_members").delete().eq("user_id", editor.id).eq("trip_id", trip.id).select("id")).data).toHaveLength(1);
	for (const id of ids) {
		const removed = await owner.client.rpc("save_expense_change", await command(id, "delete"));
		expect(removed.error).toBeNull();
		expect(removed.data).toMatchObject({ changed: true, expense_id: id });
	}
});

it("departed legacy debt survives child replacement, disclosure and delete; explicit lifecycle cleanup still works", async () => {
	const { owner, editor, viewer, trip, admin } = fixture.ready();
	const legacy = await owner.client.rpc("create_expense_with_participants", {
		p_trip_id: trip.id, p_schedule_id: null, p_title: "legacy", p_total_amount: 20000, p_currency: "KRW",
		p_fx_rate: 1, p_paid_by: viewer.id, p_expense_date: date, p_memo: memo, p_usage_type: "shared",
		p_participants: [{ user_id: editor.id, amount: 20000, is_settled: false }],
	});
	expect(legacy.error).toBeNull();
	const id = z.uuid().parse(legacy.data);
	const v2 = await createExpense();
	const missing = runLocalSql(`delete from public.expense_participant_minor where expense_participant_id in
		(select id from public.expense_participants where expense_id='${v2}' and user_id='${editor.id}') returning 1`);
	expect(missing).toEqual({ succeeded: true, output: "1" });
	const left = await editor.client.from("trip_members").delete().eq("trip_id", trip.id).eq("user_id", editor.id).select("id");
	expect(left.data).toHaveLength(1);
	const before = await snapshot();
	const child = owner.client.from("expense_participants");
	expect((await child.update({ user_id: owner.id }).eq("expense_id", id)).error?.message).toBe("expense_locked");
	expect((await child.delete().eq("expense_id", id)).error?.message).toBe("expense_locked");
	const disclosure = await owner.client.rpc("set_expense_visibility", { p_expense_id: id, p_visibility: "private" });
	expect(disclosure.error).not.toBeNull();
	for (const target of [id, v2]) {
		expect((await owner.client.from("expenses").delete().eq("id", target)).error?.message).toBe("expense_locked");
	}
	expect(await snapshot()).toEqual(before);
	const reconcile = await admin.rpc("reconcile_account_erasure_expenses", { p_subject_id: editor.id });
	expect(reconcile.error).toBeNull();
	expect(reconcile.data).toBeTrue();
	const remaining = await admin.from("expense_participants").select("user_id").in("expense_id", [id, v2]);
	expect(remaining.data).toEqual([{ user_id: viewer.id }]);
});

it("whole-trip cascade removes a departed debtor's envelope without enabling individual deletes", async () => {
	const { owner, editor, trip, admin } = fixture.ready();
	const id = await createExpense();
	const left = await editor.client.from("trip_members").delete().eq("trip_id", trip.id).eq("user_id", editor.id).select("id");
	expect(left.data).toHaveLength(1);
	expect((await owner.client.from("expenses").delete().eq("id", id)).error?.message).toBe("expense_locked");
	const deleted = await admin.from("trips").delete().eq("id", trip.id).select("id");
	expect(deleted.data).toEqual([{ id: trip.id }]);
	expect(runLocalSql(`select (select count(*) from public.expenses where id='${id}'),
		(select count(*) from public.expense_participants where expense_id='${id}'),
		(select count(*) from public.expense_currency_ledger where expense_id='${id}')`))
		.toEqual({ succeeded: true, output: "0|0|0" });
});

it("departed debt cannot be assigned to a replacement through the old amount RPC", async () => {
	const { owner, editor, trip } = fixture.ready();
	const id = await createExpense();
	const left = await editor.client.from("trip_members").delete().eq("user_id", editor.id).eq("trip_id", trip.id).select("id");
	expect(left.data).toHaveLength(1);
	const current = await snapshot();
	expect(current.complete).toBeFalse();
	const replaced = await owner.client.rpc("update_expense_v2_amounts", {
		p_expense_id: id, p_original_amount_minor: 20000, p_original_currency: "KRW", p_base_amount_minor: 20000,
		p_fx_to_base: 1, p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null,
		p_rate_date: null, p_fetched_at: null, p_participant_ids: [owner.id], p_participant_amounts_minor: [20000],
	});
	expect(replaced.error?.message).toBe("expense_locked");
	expect(await snapshot()).toEqual(current);
});

it("inverse legacy mismatch cannot be collected; only its payer can keep and reopen it", async () => {
	const { editor, viewer, trip } = fixture.ready();
	const id = await createExpense();
	const seed = runLocalSql(`begin; lock table public.expense_participants in access exclusive mode;
		alter table public.expense_participants disable trigger receipt_share_guard;
		update public.expense_participants set is_settled=true,settled_at=now()
			where expense_id='${id}' and user_id='${editor.id}' returning 1;
		alter table public.expense_participants enable trigger receipt_share_guard; commit;`);
	expect(seed).toEqual({ succeeded: true, output: "1" });
	expect(await detail(id)).toMatchObject({ settlement_kind: "review", reasons: ["ambiguous_status"] });
	expect((await viewer.client.rpc("set_direct_receipt", await receipt(id, false))).error?.message).toBe("expense_locked");
	for (const decision of ["keep_closed", "reopen"]) {
		const reviewed = await viewer.client.rpc("review_expense", {
			p_trip_id: trip.id, p_expense_id: id, p_decision: decision,
			p_expected_revision: (await snapshot()).revision, p_request_id: crypto.randomUUID(),
		});
		expect(reviewed.error).toBeNull();
		expect((await detail(id)).legacy_closed).toBe(decision === "keep_closed");
	}
	expect((await snapshot()).balances.find((b) => b.user_id === editor.id)?.net_minor).toBe("-10000");
});
