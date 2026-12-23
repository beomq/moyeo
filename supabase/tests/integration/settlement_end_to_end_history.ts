import { expect } from "bun:test";
import { readdirSync } from "node:fs";
import { z } from "zod";
import {
	createGlobalTripFixture, readLocalSupabaseStatus, type ReadyGlobalTripFixture,
} from "./global_trip_test_support";
import { expense, openArgs, readBook, readPreview, sql, success } from "./settlement_batch_support";

const date = "2026-09-01";

async function seed(f: ReadyGlobalTripFixture, prior: boolean) {
	const { owner: a, viewer: b, editor: c, trip } = f;
	const common = { p_trip_id: trip.id, p_schedule_id: null, p_expense_date: date, p_usage_type: "shared", p_memo: "{}" };
	const draft = { ...common, p_place_id: null, p_title: "draft-only", p_original_currency: "USD",
		p_original_amount_minor: "37", p_paid_by: b.id, p_participant_ids: [c.id], p_idempotency_key: `prior:${c.id}:1` };
	const confirmed = { ...draft, p_title: "prior confirmed", p_original_currency: "KRW",
		p_original_amount_minor: "700", p_base_amount_minor: "700", p_paid_by: a.id, p_fx_to_base: "1",
		p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null, p_fetched_at: null, p_rate_date: null,
		p_participant_amounts_minor: ["700"], p_idempotency_key: crypto.randomUUID() };
	const paid = z.uuid().parse(await success(a, "create_expense_v2", confirmed));
	const conflict = await expense(f, { payer: b, shares: [[c, 900]] });
	if (prior) {
		// Both old PATCHes were permitted. Only the first parent has a matching receipt.
		const child = await a.client.from("expense_participants").update({
			is_settled: true, settled_at: "2026-09-02T12:00:00Z",
		}).eq("expense_id", paid).eq("user_id", c.id).select("user_id");
		expect(child.error).toBeNull();
		expect(child.data).toEqual([{ user_id: c.id }]);
		for (const id of [paid, conflict]) {
			const patch = await a.client.from("expenses").update({ settlement_status: "settled",
				...(id === paid ? { memo: JSON.stringify({ settledSplits: { [c.id]: true } }) } : {}),
			}).eq("id", id).select("id");
			expect(patch.error).toBeNull();
			expect(patch.data).toEqual([{ id }]);
		}
	} else {
		await success(a, "set_direct_receipt", { p_expense_id: paid, p_user_id: c.id, p_received: true,
			p_request_id: crypto.randomUUID(), p_expected_revision: (await readBook(f)).revision });
	}
	const legacy = z.uuid().parse(await success(a, "create_expense_with_participants", {
		...common, p_title: "legacy", p_total_amount: 200, p_currency: "KRW", p_fx_rate: 1, p_paid_by: b.id,
		p_participants: [{ user_id: c.id, amount: 200, is_settled: false }],
	}));
	const secret = crypto.randomUUID();
	const personal = await a.client.from("expenses").insert({
		id: secret, trip_id: trip.id, created_by: a.id, paid_by: a.id, title: "owner-only",
		expense_date: date, currency: "KRW", total_amount: 9876, fx_rate: 1,
		usage_type: "individual", visibility: "private", memo: "{}",
	}).select("id");
	expect(personal.error).toBeNull();
	expect(personal.data).toEqual([{ id: secret }]);
	const draftId = z.uuid().parse(await success(a, "save_expense_currency_draft", draft));
	return { paid, confirmed, conflict, legacy, secret, draft, draftId, prior };
}

type History = Awaited<ReturnType<typeof seed>>;

async function privacy(f: ReadyGlobalTripFixture, h: History) {
	for (const actor of [f.owner, f.viewer, f.editor, f.outsider]) {
		for (const [table, id] of [["expenses", h.secret], ["expense_currency_drafts", h.draftId]] as const) {
			const reply = await actor.client.from(table).select("id").eq("id", id);
			expect(reply.error).toBeNull();
			expect(reply.data).toEqual(actor === f.owner ? [{ id }] : []);
		}
	}
}

async function reconcile(f: ReadyGlobalTripFixture, h: History) {
	const { owner: a, viewer: b, editor: c, trip } = f;
	const scope = { p_trip_id: trip.id };
	await privacy(f, h);
	expect(await success(a, "save_expense_currency_draft", h.draft)).toBe(h.draftId);
	expect(await success(a, "create_expense_v2", h.confirmed)).toBe(h.paid);
	const book = await readBook(f, b);
	expect(book).toMatchObject({ complete: false, active_batch: null, batch_history: [],
		reasons: h.prior ? ["ambiguous_status", "draft", "legacy"] : ["draft", "legacy"] });
	expect((await a.client.rpc("preview_trip_settlement", scope)).error?.message).toBe("settlement_incomplete");
	expect((await a.client.rpc("open_settlement_batch", openArgs(f, book.revision))).error?.message)
		.toBe("settlement_incomplete");
	expect((await f.outsider.client.rpc("trip_settlement_snapshot", scope)).error?.message).toBe("trip_not_found");
	for (const actor of [a, b, c]) {
		const snapshot = await success(actor, "trip_settlement_snapshot", scope);
		expect(snapshot).toMatchObject({ visible_count: actor === a ? 4 : 3, public_count: 3, ledger_count: 2,
			confirmed_total_minor: "1600" });
		const v = z.object({ revision: z.string(), viewer_revision: z.string() }).parse(snapshot);
		const page = await success(actor, "trip_expense_page", {
			...scope, p_revision: v.revision, p_viewer_revision: v.viewer_revision, p_limit: 100,
		});
		const ids = z.object({ next: z.null(), rows: z.array(z.object({ id: z.uuid() })) }).parse(page);
		expect(ids.rows.map(row => row.id).sort()).toEqual([
			h.paid, h.conflict, h.legacy, ...(actor === a ? [h.secret] : []),
		].sort());
		const detail = await actor.client.rpc("trip_expense_detail", { ...scope, p_expense_id: h.secret });
		if (actor === a) {
			expect(detail.error).toBeNull();
			expect(detail.data).toMatchObject({ title: "owner-only", visibility: "private", ledger: null });
		} else {
			expect(detail.error?.message).toBe("expense_not_found");
			expect(detail.data).toBeNull();
			for (const token of [h.secret, "owner-only", h.draftId, "draft-only"]) {
				expect(JSON.stringify([snapshot, page])).not.toContain(token);
			}
		}
	}
	const detail = (id: string) => success(c, "trip_expense_detail", { ...scope, p_expense_id: id });
	expect(await detail(h.paid)).toMatchObject({ settlement_kind: "direct", settlement_status: "settled",
		shares: [{ user_id: c.id, amount_minor: "700", is_settled: true, settled_at: expect.any(String) }] });
	expect(await detail(h.legacy)).toMatchObject({ settlement_kind: "review", reasons: ["legacy"], ledger: null });
	const review = async (id: string, decision: string) => ({ ...scope, p_expense_id: id, p_decision: decision,
		p_expected_revision: (await readBook(f)).revision, p_request_id: crypto.randomUUID() });
	if (h.prior) {
		expect(await detail(h.conflict)).toMatchObject({ reasons: ["ambiguous_status"], settlement_kind: "review" });
		const keep = await review(h.conflict, "keep_closed");
		expect((await a.client.rpc("review_expense", keep)).error?.message).toBe("review_denied");
		await success(b, "review_expense", keep);
		expect(await detail(h.conflict)).toMatchObject({ settlement_kind: "batch", legacy_closed: true,
			batch_id: null, batch_history: [], shares: [{ is_settled: false, settled_at: null }] });
		await success(b, "review_expense", await review(h.conflict, "reopen"));
	}
	await success(a, "review_expense", { ...await review(h.legacy, "ledger"), p_data: {
		original_currency: "KRW", original_amount_minor: "200", base_amount_minor: "200",
		fx_kind: "same_currency", fx_to_base: "1", shares: { [c.id]: "200" },
	} });
	expect((await readBook(f, c)).reasons).toEqual(["draft"]);
	const fx = { p_base_amount_minor: "481", p_fx_to_base: "1300", p_fx_kind: "manual_actual",
		p_provider: null, p_quoted_at: null, p_rate_date: null, p_fetched_at: null, p_participant_amounts_minor: ["481"] };
	const finalize = () => success(a, "finalize_expense_currency_draft", { ...fx, p_draft_id: h.draftId });
	const finalized = z.uuid().parse(await finalize());
	expect(await finalize()).toBe(finalized);
	expect(await success(a, "create_expense_v2", { ...h.draft, ...fx })).toBe(finalized);
	const final = await readBook(f, b);
	expect(final).toMatchObject({ complete: true, confirmed_total_minor: "2281", shared_total_minor: "2281",
		active_batch: null, batch_history: [], pending: { expense_ids: [finalized, h.legacy, h.conflict].sort(),
			share_count: 3, outstanding_minor: "1581" } });
	const preview = await readPreview(f);
	expect(preview.transfers).toEqual([{ from_user_id: c.id, to_user_id: b.id, amount_minor: "1581" }]);
	return [final.confirmed_total_minor, final.pending.outstanding_minor, preview.transfers[0].amount_minor];
}

export async function freshHistory(f: ReadyGlobalTripFixture) {
	return reconcile(f, await seed(f, false));
}

// Explicit standalone rehearsal only. Never migrate a stack during test discovery.
async function upgrade() {
	const { withOwnedStack } = await import("../../scripts/moyeo_qa");
	const dir = Bun.env.MOYEO_LOCAL_SUPABASE_WORKDIR;
	const qa = async (action: "verify-owner" | "apply-pending") => {
		const child = Bun.spawn([process.execPath, "run", "./supabase/scripts/moyeo_qa.ts", action],
			{ env: process.env, stdin: "ignore", stdout: "ignore", stderr: "inherit", timeout: 120000 });
		expect(await child.exited).toBe(0);
	};
	await qa("verify-owner");
	withOwnedStack(dir, readLocalSupabaseStatus, stack => {
		expect([stack.lane, stack.upgrade, stack.nativeRuntime]).toEqual(["43", "before", true]);
	});
	const versions = readdirSync("supabase/migrations").filter(n => n.endsWith(".sql")).sort().map(n => n.slice(0, 12));
	const ledger = () => sql(`select string_agg(version,',' order by xmin::text::bigint,ctid)
		from supabase_migrations.schema_migrations`).split(",");
	const baseline = versions.filter(v => v < "202612210001");
	expect(ledger()).toEqual(baseline);
	const fixture = await createGlobalTripFixture();
	try {
		const f = fixture.ready();
		const h = await seed(f, true);
		await privacy(f, h);
		const records = () => sql(`select jsonb_agg(jsonb_build_array(e,l,p,m) order by e.id,p.id),
			(select jsonb_agg(to_jsonb(d)-'idempotency_key') from public.expense_currency_drafts d
				where d.trip_id='${f.trip.id}')
			from public.expenses e left join public.expense_currency_ledger l on l.expense_id=e.id
			left join public.expense_participants p on p.expense_id=e.id
			left join public.expense_participant_minor m on m.expense_participant_id=p.id
			where e.trip_id='${f.trip.id}'`);
		const before = records();
		expect(before).toContain("2026-09-02T12:00:00");
		console.log("STAGE prior", baseline.length, "confirmed conflict legacy private draft");
		await qa("verify-owner");
		await qa("apply-pending");
		await qa("verify-owner");
		expect(ledger()).toEqual(versions);
		expect(records()).toBe(before);
		console.log("STAGE preserved", versions.length);
		const amounts = await reconcile(f, h);
		console.log("CHECK upgraded", ...amounts);
	} finally {
		expect(await fixture.cleanup()).toBe(0);
	}
}

if (import.meta.main) {
	if (Bun.argv.length !== 3 || Bun.argv[2] !== "--upgrade") throw new TypeError("expected --upgrade");
	await upgrade();
}
