import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture, type ReadyGlobalTripFixture } from "./global_trip_test_support";
import { batchGuards } from "./settlement_batch_guards";
import {
	cancelArgs, confirmArgs, expense, openArgs, openBatch, readBook, readPreview, result, sql, success,
} from "./settlement_batch_support";

let fixture: GlobalTripFixture;
let f: ReadyGlobalTripFixture;
beforeEach(async () => {
	fixture = new GlobalTripFixture();
	await fixture.initialize();
	f = fixture.ready();
}, 60_000);
afterEach(async () => {
	expect(await fixture.cleanup()).toBe(0);
}, 60_000);

describe("double-confirm", () => batchGuards(() => f));

describe("net-receive-reverse", () => {
	it.each(["creditors", "debtors"])("sorts %s tied by UUID once, without re-sorting residuals", async (side) => {
		const { owner, editor, viewer, outsider, trip, admin } = f;
		expect((await admin.from("trip_members").insert({ user_id: outsider.id, trip_id: trip.id,
			role: "viewer", status: "accepted", joined_at: new Date().toISOString() })).error).toBeNull();
		const [a, b, c, d] = [owner, editor, viewer, outsider].sort((x, y) => x.id < y.id ? -1 : 1);
		if (side === "creditors") {
			await expense(f, { payer: b, shares: [[c, 2], [d, 2]] });
			await expense(f, { payer: a, shares: [[d, 4]] });
		} else {
			await expense(f, { payer: a, shares: [[c, 2]] });
			await expense(f, { payer: b, shares: [[d, 4], [c, 2]] });
		}
		const opened = await openBatch(f);
		const routes = opened.transfers.map((t) => [t.from_user_id, t.to_user_id, t.amount_minor]);
		expect(routes).toEqual(side === "creditors" ?
			[[d.id, a.id, "4"], [d.id, b.id, "2"], [c.id, b.id, "2"]] :
			[[c.id, b.id, "4"], [d.id, b.id, "2"], [d.id, a.id, "2"]]);
	});

	it("whole-trip deletion removes the open batch, allocations, transfers, events and keys", async () => {
		const { admin, owner, editor, trip } = f;
		const id = await expense(f, { payer: editor, shares: [[owner, 5]] });
		const opened = await openBatch(f);
		const inventory = () => sql(`select
			(select count(*) from private.settlement_batches where trip_id='${trip.id}'),
			(select count(*) from private.settlement_batch_shares where batch_id='${opened.batch_id}'),
			(select count(*) from private.settlement_transfers where batch_id='${opened.batch_id}'),
			(select count(*) from private.settlement_events where batch_id='${opened.batch_id}'),
			(select count(*) from private.settlement_expense_locks where expense_id='${id}'),
			(select count(*) from private.settlement_commands where trip_id='${trip.id}')`);
		expect(inventory()).toBe("1|1|1|1|1|1");
		const removed = await admin.from("trips").delete().eq("id", trip.id).select("id");
		expect(removed.error).toBeNull();
		expect(removed.data).toEqual([{ id: trip.id }]);
		expect(inventory()).toBe("0|0|0|0|0|0");
	});

	it("distinguishes two offsetting open shares from nothing owed and requires explicit no-transfer consent", async () => {
		const { owner, editor, trip } = f;
		await expense(f, { payer: owner, shares: [[editor, 8]] });
		await expense(f, { payer: editor, shares: [[owner, 8]] });
		const book = z.looseObject({ revision: z.string(), balances: z.array(z.object({ net_minor: z.string() })) })
			.parse(await success(owner, "trip_settlement_snapshot", { p_trip_id: trip.id }));
		expect(book.balances.map((b) => b.net_minor)).toEqual(["0", "0"]);
		expect(book.pending).toMatchObject({ share_count: 2, expense_count: 2, outstanding_minor: "16" });
		expect(await readPreview(f)).toMatchObject({ transfers: [], zero_net: true, revision: book.revision });
		const args = openArgs(f, book.revision);
		expect((await owner.client.rpc("open_settlement_batch", args)).error?.message).toBe("zero_net_confirmation_required");
		const closed = result.parse(await success(owner, "open_settlement_batch", { ...args, p_confirm_zero_net: true }));
		expect(closed.status).toBe("closed");
		expect(await readBook(f)).toMatchObject({
			active_batch: null, pending: { share_count: 0 }, batch_history: [{ status: "closed", transfers: [] }],
		});
		expect((await owner.client.rpc("open_settlement_batch", openArgs(f, closed.revision))).error?.message).toBe("nothing_pending");
		expect(await success(owner, "request_batch_cancel", cancelArgs(closed))).toMatchObject({ status: "cancelled" });
		expect((await readBook(f)).pending.share_count).toBe(2);
	});

	it("closes A→B→C via viewer C only without creating B's receipt or changing spending", async () => {
		const { owner: a, editor: b, viewer: c, trip } = f;
		const first = await expense(f, { payer: b, shares: [[a, 10000]] });
		const second = await expense(f, { author: b, payer: c, shares: [[b, 10000]] });
		const original = () => sql(`select jsonb_agg(to_jsonb(p) order by p.id) from public.expense_participants p
			where p.expense_id in ('${first}','${second}')`);
		const before = original();
		const summary = () => success(a, "trip_currency_summary", { p_trip_id: trip.id });
		const totals = await summary();
		const view = await readPreview(f, c);
		expect(view).toMatchObject({ can_open: false, share_count: 2, expense_ids: [first, second].sort(),
			transfers: [{ from_user_id: a.id, to_user_id: c.id, amount_minor: "10000" }] });
		const opened = await openBatch(f);
		const args = confirmArgs(opened, opened.transfers[0].transfer_id);
		const paid = result.parse(await success(c, "confirm_settlement_transfer", args));
		expect(paid).toMatchObject({ status: "closed", batch_version: "2", transfer_id: args.p_transfer_id });
		const final = await readBook(f, b);
		expect(final).toMatchObject({ active_batch: null, complete: true, shared_total_minor: "20000",
			batch_history: [{ transfers: [{ received_by: c.id }], remaining_transfers: [] }] });
		expect(final.balances.map((p) => p.net_minor)).toEqual(["0", "0", "0"]);
		expect(original()).toBe(before);
		expect(await summary()).toEqual(totals);
		expect(sql(`select count(*) from public.expenses where id in ('${first}','${second}') and settlement_status='settled'`)).toBe("2");
		expect(sql(`select count(*) from private.direct_receipt_events where expense_id in ('${first}','${second}')`)).toBe("0");
	});

	it("preserves a direct receipt, freezes two routes, queues new expenses and releases only after both reversals", async () => {
		const { owner: a, editor: b, viewer: c, trip } = f;
		const id = await expense(f, { payer: b, shares: [[c, 20], [a, 80]] });
		const other = await expense(f, { payer: c, shares: [[a, 50]], author: b });
		const detail = (key: string) => success(b, "trip_expense_detail", { p_trip_id: trip.id, p_expense_id: key });
		const direct = { p_expense_id: id, p_user_id: c.id, p_received: true,
			p_expected_revision: (await readBook(f)).revision, p_request_id: crypto.randomUUID() };
		await success(b, "set_direct_receipt", direct);
		const raw = z.looseObject({ expense_participants: z.array(z.object({ id: z.uuid(), user_id: z.uuid(),
			is_settled: z.boolean(), settled_at: z.string().nullable() })) });
		const initial = raw.parse(await detail(id));
		const debtor = z.uuid().parse(initial.expense_participants.find((p) => p.user_id === a.id)?.id);
		const book = await readBook(f, b);
		const opened = await openBatch(f);
		expect(opened).toMatchObject({ expense_count: 2, share_count: 2, outstanding_minor: "130", transfers: [
			{ from_user_id: a.id, to_user_id: b.id, amount_minor: "80" },
			{ from_user_id: a.id, to_user_id: c.id, amount_minor: "50" },
		] });
		expect((await b.client.rpc("trip_expense_page", { p_trip_id: trip.id, p_revision: book.revision,
			p_viewer_revision: book.viewer_revision })).error?.message).toBe("stale");
		const [first, second] = opened.transfers;
		const one = result.parse(await success(b, "confirm_settlement_transfer", confirmArgs(opened, first.transfer_id)));
		expect(one).toMatchObject({ status: "partial", batch_version: "2" });
		const added = await expense(f, { payer: a, shares: [[c, 200]] });
		const partial = await readBook(f, c);
		expect(partial.pending).toMatchObject({ expense_ids: [added], share_count: 1, outstanding_minor: "200" });
		expect(partial.active_batch).toMatchObject({ batch_version: "2", remaining_transfers: [
			{ transfer_id: second.transfer_id, amount_minor: "50", can_confirm: true },
		] });
		expect(partial.balances.find((p) => p.user_id === c.id)?.net_minor).toBe("50");
		expect(await detail(added)).toMatchObject({ settlement_kind: "open", waiting: true, can_confirm_direct_receipt: false });
		const scoped = await detail(id);
		expect(scoped).toMatchObject({ settlement_kind: "batch", settlement_status: "unsplit", legacy_closed: false,
			can_confirm_direct_receipt: false, batch_id: opened.batch_id, batch: { participant_ids: [debtor],
				status: "partial", transfers: [{ received_by: b.id }, { received_by: null }] } });
		expect((await a.client.rpc("preview_trip_settlement", { p_trip_id: trip.id })).error?.message).toBe("batch_active");
		expect((await b.client.rpc("set_direct_receipt", { ...direct, p_received: false,
			p_expected_revision: partial.revision, p_request_id: crypto.randomUUID() })).error?.message).toBe("expense_locked");
		const finished = result.parse(await success(c, "confirm_settlement_transfer", confirmArgs(one, second.transfer_id)));
		expect(finished).toMatchObject({ status: "closed", batch_version: "3", affected_ids: [id, other].sort() });
		expect(await readPreview(f)).toMatchObject({ expense_ids: [added],
			transfers: [{ from_user_id: c.id, to_user_id: a.id, amount_minor: "200" }] });
		const next = await openBatch(f);
		expect((await a.client.rpc("request_batch_cancel", cancelArgs(finished))).error?.message).toBe("batch_active");
		expect(await success(a, "request_batch_cancel", cancelArgs(next))).toMatchObject({ status: "cancelled" });
		const cancel = result.parse(await success(a, "request_batch_cancel", cancelArgs(finished)));
		expect(cancel.status).toBe("cancelling");
		const ack = { ...confirmArgs(cancel, first.transfer_id), p_reason: "returned" };
		expect((await a.client.rpc("ack_batch_reversal", ack)).error?.message).toBe("transfer_denied");
		expect((await b.client.rpc("ack_batch_reversal", { ...ack, p_reason: "refund" })).error?.message).toBe("invalid_reversal");
		const half = result.parse(await success(b, "ack_batch_reversal", ack));
		expect(half.status).toBe("cancelling");
		expect(await detail(id)).toMatchObject({ settlement_status: "settled", batch_id: opened.batch_id });
		expect((await readBook(f)).pending.expense_ids).toEqual([added]);
		expect((await c.client.rpc("ack_batch_reversal", { ...confirmArgs(cancel, second.transfer_id),
			p_reason: "mistaken" })).error?.message).toBe("stale");
		const all = await success(c, "ack_batch_reversal", { ...confirmArgs(half, second.transfer_id), p_reason: "mistaken" });
		expect(all).toMatchObject({ status: "cancelled", batch_version: "6" });
		const released = raw.parse(await detail(id));
		expect(released.expense_participants).toEqual(initial.expense_participants);
		expect(released).toMatchObject({ settlement_status: "unsplit", settlement_kind: "open", batch_id: null,
			memo: initial.memo, can_confirm_direct_receipt: true });
		const restored = await readPreview(f);
		expect(restored).toMatchObject({ expense_ids: [id, other, added].sort(), share_count: 3, outstanding_minor: "330",
			transfers: [{ from_user_id: c.id, to_user_id: b.id, amount_minor: "80" },
				{ from_user_id: c.id, to_user_id: a.id, amount_minor: "70" }] });
		const again = await openBatch(f);
		expect(again.batch_id).not.toBe(opened.batch_id);
		expect(sql(`select count(*),count(*) filter(where released_at is null) from private.settlement_batch_shares
			where participant_id='${debtor}'`)).toBe("2|1");
	});

	it("halts a partially received batch until only the paid route is reversed", async () => {
		const { owner, editor, viewer } = f;
		await expense(f, { payer: viewer, shares: [[owner, 6], [editor, 4]] });
		const opened = await openBatch(f);
		const [first, second] = opened.transfers;
		const one = result.parse(await success(viewer, "confirm_settlement_transfer", confirmArgs(opened, first.transfer_id)));
		const stop = result.parse(await success(owner, "request_batch_cancel", cancelArgs(one)));
		const blocked = confirmArgs(stop, second.transfer_id);
		expect((await viewer.client.rpc("confirm_settlement_transfer", blocked)).error?.message).toBe("batch_state");
		expect((await viewer.client.rpc("ack_batch_reversal", { ...blocked, p_reason: "returned" })).error?.message).toBe("batch_state");
		expect((await readBook(f, viewer)).active_batch).toMatchObject({ status: "cancelling", remaining_transfers: [],
			transfers: [{ can_reverse: true }, { can_reverse: false, can_confirm: false }] });
		expect(await success(viewer, "ack_batch_reversal", { ...confirmArgs(stop, first.transfer_id), p_reason: "mistaken" }))
			.toMatchObject({ status: "cancelled" });
		expect((await readPreview(f)).share_count).toBe(2);
	});

	it("rechecks ownership on key replay; departure of a zero-net intermediary suspends fixed routes until same-ID rejoin", async () => {
		const { owner, editor, viewer, trip, admin } = f;
		await expense(f, { payer: editor, shares: [[owner, 10]] });
		await expense(f, { payer: viewer, shares: [[editor, 10]] });
		const args = openArgs(f, (await readPreview(f)).revision);
		const opened = result.parse(await success(owner, "open_settlement_batch", args));
		const original = (await readBook(f)).active_batch;
		const id = z.uuid().parse(original?.transfers[0]?.transfer_id);
		expect((await editor.client.from("trip_members").delete().eq("trip_id", trip.id)
			.eq("user_id", editor.id).select("id")).data).toHaveLength(1);
		expect(await readBook(f, viewer)).toMatchObject({ complete: false, reasons: ["departed"],
			active_batch: { status: "review", remaining_transfers: [], can_cancel: false, review_reason: "departed" } });
		expect((await viewer.client.rpc("confirm_settlement_transfer", confirmArgs(opened, id))).error?.message).toBe("batch_review");
		expect((await owner.client.rpc("request_batch_cancel", cancelArgs(opened))).error?.message).toBe("batch_review");
		expect((await admin.from("trip_members").insert({ trip_id: trip.id, user_id: editor.id,
			status: "accepted", role: "editor", joined_at: new Date().toISOString() })).error).toBeNull();
		expect((await readBook(f)).active_batch?.transfers).toEqual(original?.transfers);
		expect((await viewer.client.rpc("confirm_settlement_transfer", confirmArgs(opened, id))).error?.message).toBe("stale");
		expect(await success(owner, "transfer_trip_ownership", { p_trip_id: trip.id, p_new_owner_id: editor.id })).toBe(editor.id);
		expect((await owner.client.rpc("open_settlement_batch", args)).error?.message).toBe("trip_owner_required");
		const current = (await readBook(f, editor)).active_batch;
		if (!current) throw new TypeError("batch_missing_after_transfer");
		expect((await owner.client.rpc("request_batch_cancel", cancelArgs(current))).error?.message).toBe("trip_owner_required");
		expect((await editor.client.rpc("confirm_settlement_transfer", confirmArgs(current, id))).error?.message).toBe("transfer_denied");
		expect(await success(editor, "request_batch_cancel", cancelArgs(current))).toMatchObject({ status: "cancelled" });
	});
});
