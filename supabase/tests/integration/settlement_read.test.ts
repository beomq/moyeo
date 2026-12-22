import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture, runLocalSql } from "./global_trip_test_support";

const decimal = z.string().regex(/^\d+$/);
const version = z.object({ revision: decimal, viewer_revision: decimal });
const cursor = z.object({ expense_date: z.iso.date(), id: z.uuid() });
const envelope = version.extend({
	rows: z.array(cursor).max(100),
	next: cursor.nullable(),
});
const snapshotSchema = version.extend({
	base_currency: z.literal("KRW"), exponent: z.literal(0),
	public_count: z.int(), visible_count: z.int(), ledger_count: z.int(),
	confirmed_total_minor: decimal, shared_total_minor: decimal,
	complete: z.boolean(), reasons: z.array(z.string()), active_batch: z.null(),
	balances: z.array(z.object({
		user_id: z.uuid(), net_minor: z.string().regex(/^-?\d+$/),
		paid_minor: decimal, owed_minor: decimal,
	})),
});
const date = "2026-09-01";
let fixture: GlobalTripFixture;

beforeEach(async () => {
	fixture = new GlobalTripFixture();
	await fixture.initialize();
}, 60_000);
afterEach(async () => {
	expect(await fixture.cleanup()).toBe(0);
}, 60_000);

async function snapshot(actor = fixture.ready().owner) {
	const result = await actor.client.rpc("trip_settlement_snapshot", { p_trip_id: fixture.ready().trip.id });
	expect(result.error).toBeNull();
	return snapshotSchema.parse(result.data);
}

function pageArgs(v: z.infer<typeof version>, after?: z.infer<typeof cursor>) {
	return {
		p_trip_id: fixture.ready().trip.id, p_revision: v.revision, p_viewer_revision: v.viewer_revision,
		p_after_date: after?.expense_date ?? null, p_after_id: after?.id ?? null,
	};
}

type ManualFx = { readonly original: number; readonly base: number; readonly rate: string };

async function expense(memo = "{}", usage = "shared", fx?: ManualFx) {
	const { trip, owner, editor, viewer } = fixture.ready();
	const result = await owner.client.rpc("create_expense_v2", {
		p_trip_id: trip.id, p_schedule_id: null, p_place_id: null, p_title: "shared",
		p_original_amount_minor: fx?.original ?? 100, p_original_currency: fx ? "USD" : "KRW",
		p_base_amount_minor: fx?.base ?? 100, p_fx_to_base: fx?.rate ?? 1,
		p_fx_kind: fx ? "manual_actual" : "same_currency", p_provider: null, p_quoted_at: null,
		p_rate_date: null, p_fetched_at: null, p_paid_by: viewer.id, p_expense_date: date,
		p_memo: memo, p_usage_type: usage, p_participant_ids: fx ? [editor.id] : [owner.id, editor.id, viewer.id],
		p_participant_amounts_minor: fx ? [fx.base] : [60, 40, 0], p_idempotency_key: crypto.randomUUID(),
	});
	expect(result.error).toBeNull();
	return z.uuid().parse(result.data);
}

describe("cap-and-shares", () => {
	it.each([
		{ original: 100, base: 12345, rate: "12345.123456789123" },
		{ original: 1000000000, base: 1, rate: "0.000000100000" },
	])("preserves the stored decimal FX rate on both wire paths: %j", async (fx) => {
		const { owner, trip } = fixture.ready();
		const id = await expense("{}", "shared", fx);
		const stored = runLocalSql(`select fx_to_base::text from public.expense_currency_ledger where expense_id='${id}'`);
		expect(stored).toEqual({ succeeded: true, output: fx.rate });
		const v = await snapshot();
		expect(v.complete).toBeTrue();
		const page = await owner.client.rpc("trip_expense_page", pageArgs(v));
		const detail = await owner.client.rpc("trip_expense_detail", { p_trip_id: trip.id, p_expense_id: id });
		expect([page.error, detail.error]).toEqual([null, null]);
		const row = z.object({ id: z.literal(id), fx_rate: z.number(), ledger: z.object({
			fx_to_base: z.union([z.string(), z.number()]),
			original_amount_minor: z.literal(String(fx.original)), base_amount_minor: z.literal(String(fx.base)),
		}) });
		const [listed] = z.object({ rows: z.tuple([row]) }).parse(page.data).rows;
		const rates = [listed.ledger.fx_to_base, row.parse(detail.data).ledger.fx_to_base];
		expect(rates).toEqual([stored.output, stored.output]);
		expect(rates.map((rate) => typeof rate)).toEqual(["string", "string"]);
	});

	it("returns the whole ledger and each same-day ID once across the REST cap", async () => {
		const { owner, editor, trip } = fixture.ready();
		const expected: string[] = [];
		for (const size of [999, 1000, 1001]) {
			const written = runLocalSql(`
				begin;
				set local request.jwt.claim.sub='${owner.id}';
				select public.create_expense_v2('${trip.id}',null,null,'boundary',100,'KRW',100,1,
					'same_currency',null,null,null,null,'${owner.id}','${date}','{}','shared',
					array['${owner.id}','${editor.id}']::uuid[],array[60,40]::bigint[],'cap-' || n)
				from generate_series(${expected.length + 1},${size}) n;
				commit;
			`);
			expect(written.succeeded).toBeTrue();
			expected.push(...z.array(z.uuid()).parse(written.output.split("\n")));
			expect(expected).toHaveLength(size);
			if (size === 1001) {
				const raw = await owner.client.from("expenses").select("id", { count: "exact" }).eq("trip_id", trip.id);
				expect(raw.error).toBeNull();
				expect(raw.count).toBe(1001);
				expect(raw.data).toHaveLength(1000);
			}
			const v = await snapshot();
			expect(v).toMatchObject({
				public_count: size, visible_count: size, ledger_count: size, complete: true, reasons: [],
				confirmed_total_minor: String(size * 100), shared_total_minor: String(size * 100),
			});
			expect(v.balances).toContainEqual({
				user_id: owner.id, net_minor: String(size * 40), paid_minor: String(size * 100), owed_minor: String(size * 60),
			});
			const ids: string[] = [];
			let after: z.infer<typeof cursor> | undefined;
			do {
				const result = await owner.client.rpc("trip_expense_page", { ...pageArgs(v, after), p_limit: 250 });
				expect(result.error).toBeNull();
				const page = envelope.parse(result.data);
				expect(version.parse(page)).toEqual(version.parse(v));
				expect(page.rows).toHaveLength(Math.min(size - ids.length, 100));
				ids.push(...page.rows.map((row) => row.id));
				expect(page.next).toEqual(ids.length === size ? null : cursor.parse(page.rows.at(-1)));
				after = page.next ?? undefined;
			} while (after);
			expect(ids).toEqual(expected.sort());
		}
	});

	it("excludes common funds, deposits and individual rows; only receipts change both nets", async () => {
		const { owner, editor, viewer, trip, admin } = fixture.ready();
		const id = await expense("{bad}");
		await expense('{"payerType":"shared"}');
		await expense('{"paymentType":"common"}');
		await expense('{"isDeposit":true}');
		await expense('{"paymentType":"private"}');
		await expense("{}", "individual");
		const before = await snapshot();
		expect(before).toMatchObject({ complete: true, confirmed_total_minor: "600", shared_total_minor: "100" });
		const args = { p_trip_id: trip.id, p_expense_id: id };
		const creator = await owner.client.rpc("trip_expense_detail", args);
		expect(creator.error).toBeNull();
		expect(creator.data).toMatchObject({ can_confirm_direct_receipt: false, settlement_kind: "open" });
		const receipt = await viewer.client.rpc("set_direct_receipt", {
			p_expense_id: id, p_user_id: editor.id, p_received: true,
			p_expected_revision: before.revision, p_request_id: crypto.randomUUID(),
		});
		expect(receipt.error).toBeNull();
		const persisted = await admin.from("expense_participants").select("user_id,settled_at,is_settled")
			.eq("expense_id", id).eq("user_id", editor.id).single();
		expect(persisted.error).toBeNull();
		expect(persisted.data).toMatchObject({ user_id: editor.id, is_settled: true });
		const stamp = z.iso.datetime({ offset: true }).parse(persisted.data?.settled_at);
		const after = await snapshot();
		expect(after.revision).not.toBe(before.revision);
		expect(after.complete).toBeTrue();
		expect(after.balances).toHaveLength(3);
		expect(after.balances).toEqual(expect.arrayContaining([
			{ user_id: viewer.id, paid_minor: "100", owed_minor: "0", net_minor: "60" },
			{ user_id: owner.id, paid_minor: "0", owed_minor: "60", net_minor: "-60" },
			{ user_id: editor.id, paid_minor: "0", owed_minor: "40", net_minor: "0" },
		]));
		const detail = await viewer.client.rpc("trip_expense_detail", args);
		expect(detail.error).toBeNull();
		expect(detail.data).toMatchObject({
			id, can_confirm_direct_receipt: true, ledger: { original_amount_minor: "100", base_amount_minor: "100" },
			shares: expect.arrayContaining([{ user_id: editor.id, amount_minor: "40", is_settled: true,
				settled_at: stamp }]),
		});
	});

	it("invalidates a private page only for its author", async () => {
		const { owner, editor, trip } = fixture.ready();
		const first = await snapshot(editor);
		const other = await snapshot(owner);
		const id = crypto.randomUUID();
		const inserted = await editor.client.from("expenses").insert({
			id, trip_id: trip.id, title: "hidden", total_amount: 777, currency: "KRW", fx_rate: 1,
			paid_by: editor.id, expense_date: date, created_by: editor.id, usage_type: "individual",
			visibility: "private", memo: '{"payerType":"personal","usageType":"private"}',
		});
		expect(inserted.error).toBeNull();
		expect(await snapshot(owner)).toEqual(other);
		const next = await snapshot(editor);
		expect(next.viewer_revision).not.toBe(first.viewer_revision);
		expect(next).toMatchObject({ revision: first.revision, visible_count: 1, public_count: 0, complete: true });
		expect((await editor.client.rpc("trip_expense_page", pageArgs(first))).error?.message).toBe("stale");
		const visible = await editor.client.rpc("trip_expense_page", pageArgs(next));
		expect(visible.error).toBeNull();
		expect(visible.data).toMatchObject({ rows: [{ id, ledger: null, shares: [], settlement_kind: "not_required" }] });
		const hidden = await owner.client.rpc("trip_expense_page", pageArgs(other));
		expect(hidden.error).toBeNull();
		expect(hidden.data).toMatchObject({ rows: [], next: null });
		const denied = await owner.client.rpc("trip_expense_detail", { p_trip_id: trip.id, p_expense_id: id });
		expect(denied.data).toBeNull();
		expect(denied.error?.message).toBe("expense_not_found");
		let previous = next;
		for (const visibility of ["trip", "private"]) {
			const change = await editor.client.rpc("set_expense_visibility", { p_expense_id: id, p_visibility: visibility });
			expect(change.error).toBeNull();
			const current = await snapshot(editor);
			expect(current.revision).not.toBe(previous.revision);
			expect(current.viewer_revision).not.toBe(previous.viewer_revision);
			previous = current;
		}
	});
});

describe("stale-and-departed", () => {
	it("rejects a mixed trip ID and distinguishes parent-only closure, wrong currency and legacy", async () => {
		const { admin, owner, viewer, trip, outsider, outsiderTrip } = fixture.ready();
		const id = await expense();
		const mixed = await outsider.client.rpc("trip_expense_detail", { p_trip_id: outsiderTrip.id, p_expense_id: id });
		expect(mixed.data).toBeNull();
		expect(mixed.error?.message).toBe("expense_not_found");
		const denied = await owner.client.from("expenses").update({ settlement_status: "settled" }).eq("id", id);
		expect(denied.error?.message).toBe("receipt_rpc_required");
		// Reconstruct the pre-04 parent-only record in this isolated database.
		// Exclusive DDL lock: the trigger change is never visible outside the
		// transaction, including on error. All other triggers and RLS stay on.
		const closed = runLocalSql(`begin;
			lock table public.expenses in access exclusive mode;
			alter table public.expenses disable trigger receipt_parent_guard;
			update public.expenses set settlement_status='settled' where id='${id}' returning id;
			alter table public.expenses enable trigger receipt_parent_guard;
			commit;`);
		expect(closed).toEqual({ succeeded: true, output: id });
		expect(await snapshot()).toMatchObject({ complete: false, reasons: ["ambiguous_status"] });
		const detail = await viewer.client.rpc("trip_expense_detail", { p_trip_id: trip.id, p_expense_id: id });
		expect(detail.error).toBeNull();
		expect(detail.data).toMatchObject({ settlement_kind: "review", can_confirm_direct_receipt: false });
		const wrong = await admin.from("expense_currency_ledger").update({
			base_currency: "USD", fx_kind: "manual_actual", confirmed_by: owner.id,
		}).eq("expense_id", id);
		expect(wrong.error).toBeNull();
		expect((await snapshot()).reasons).toContain("currency_mismatch");
		const removed = await admin.from("expense_currency_ledger").delete().eq("expense_id", id);
		expect(removed.error).toBeNull();
		expect(await snapshot()).toMatchObject({ complete: false, ledger_count: 0, reasons: ["ambiguous_status", "legacy"] });
	});

	it("rejects mixed cursors, changed versions and revoked membership without dropping debt", async () => {
		const { owner, editor, trip, outsider, anonymous, admin } = fixture.ready();
		await expense();
		await expense();
		const v = await snapshot();
		const first = await owner.client.rpc("trip_expense_page", { ...pageArgs(v), p_limit: 1 });
		expect(first.error).toBeNull();
		const after = cursor.parse(envelope.parse(first.data).next);
		const args = pageArgs(v, after);
		const bad = await owner.client.rpc("trip_expense_page", { ...args, p_after_id: null });
		expect(bad.error?.message).toBe("invalid_cursor");
		const left = await editor.client.from("trip_members").delete().eq("user_id", editor.id).eq("trip_id", trip.id);
		expect(left.error).toBeNull();
		expect((await owner.client.rpc("trip_expense_page", args)).error?.message).toBe("stale");
		const changed = await snapshot();
		expect(changed).toMatchObject({ complete: false, reasons: ["departed"] });
		expect(changed.balances).toContainEqual({ user_id: editor.id, paid_minor: "0", owed_minor: "80", net_minor: "-80" });
		for (const client of [editor.client, outsider.client, anonymous, admin]) {
			for (const result of await Promise.all([
				client.rpc("trip_settlement_snapshot", { p_trip_id: trip.id }),
				client.rpc("trip_expense_page", args),
				client.rpc("trip_expense_detail", { p_trip_id: trip.id, p_expense_id: after.id }),
			])) {
				expect(result.data).toBeNull();
				expect(result.error?.code).toBe(client === anonymous || client === admin ? "42501" : "P0001");
			}
		}
	});

	it("distinguishes missing minor from erasure and does not expose another author's draft", async () => {
		const { editor, trip, owner, admin } = fixture.ready();
		const id = await expense();
		const before = await snapshot();
		const erased = await admin.rpc("reconcile_account_erasure_expenses", { p_subject_id: editor.id });
		expect(erased.error).toBeNull();
		const reconciled = await snapshot();
		expect(reconciled).toMatchObject({ complete: false, reasons: ["sum_mismatch"] });
		expect(reconciled.revision).not.toBe(before.revision);
		const deleted = runLocalSql(`delete from public.expense_participant_minor m using public.expense_participants p
			where p.expense_id='${id}' and p.user_id='${owner.id}' and m.expense_participant_id=p.id returning 1`);
		expect(deleted).toEqual({ succeeded: true, output: "1" });
		const missing = await snapshot();
		expect(missing.revision).not.toBe(reconciled.revision);
		expect(missing.reasons).toContain("missing_minor");
		const draft = await editor.client.rpc("save_expense_currency_draft", {
			p_trip_id: trip.id, p_schedule_id: null, p_place_id: null, p_title: "hidden draft title",
			p_original_amount_minor: 150, p_original_currency: "USD", p_paid_by: owner.id, p_expense_date: date,
			p_memo: "{}", p_usage_type: "shared", p_participant_ids: [owner.id], p_idempotency_key: crypto.randomUUID(),
		});
		expect(draft.error).toBeNull();
		const result = await owner.client.rpc("trip_settlement_snapshot", { p_trip_id: trip.id });
		expect(result.error).toBeNull();
		expect(JSON.stringify(result.data)).not.toContain("hidden draft title");
		const current = snapshotSchema.parse(result.data);
		expect(current.revision).not.toBe(missing.revision);
		expect(current.reasons).toContain("draft");
		expect(current.complete).toBeFalse();
	});
});
