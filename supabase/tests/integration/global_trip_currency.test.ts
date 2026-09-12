import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { PostgrestError } from "@supabase/supabase-js";
import {
	GLOBAL_TRIP_TEST_DATA,
	GlobalTripFixture,
	type ReadyGlobalTripFixture,
} from "./global_trip_test_support";

type CaseTrip = { readonly id: string; readonly baseCurrency: string };
type CurrencyState = {
	readonly trip: unknown;
	readonly expenses: unknown;
	readonly ledgers: unknown;
	readonly participants: unknown;
	readonly participantMinors: unknown;
};

type V2Overrides = {
	readonly originalAmountMinor?: number;
	readonly originalCurrency?: string;
	readonly baseAmountMinor?: number | null;
	readonly fxToBase?: number | null;
	readonly fxKind?: string;
	readonly provider?: string | null;
	readonly paidBy?: string;
	readonly participantIds?: readonly string[];
	readonly participantAmountsMinor?: readonly number[];
	readonly usageType?: string;
};

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const QUOTED_AT = "2026-08-31T12:00:00.000Z";
const FETCHED_AT = "2026-08-31T12:00:01.000Z";
const RATE_DATE = "2026-08-31";

function requireUuid(value: unknown): string {
	expect(typeof value).toBe("string");
	if (typeof value !== "string") throw new TypeError("expected_uuid");
	expect(value).toMatch(UUID_PATTERN);
	return value;
}

function requireError(error: PostgrestError | null): PostgrestError {
	expect(error).not.toBeNull();
	if (error === null) throw new TypeError("expected_postgrest_error");
	return error;
}

function expectSameInstant(actual: unknown, expected: string): void {
	expect(typeof actual).toBe("string");
	expect(Date.parse(String(actual))).toBe(Date.parse(expected));
}

function v2Payload(
	trip: CaseTrip,
	ready: ReadyGlobalTripFixture,
	overrides: V2Overrides = {},
): Record<string, unknown> {
	return {
		p_trip_id: trip.id,
		p_schedule_id: null,
		p_place_id: null,
		p_title: `currency-${crypto.randomUUID()}`,
		p_original_amount_minor: overrides.originalAmountMinor ?? 10_000,
		p_original_currency: overrides.originalCurrency ?? "CHF",
		p_base_amount_minor: overrides.baseAmountMinor === undefined ? 170_000 : overrides.baseAmountMinor,
		p_fx_to_base: overrides.fxToBase === undefined ? 1_700 : overrides.fxToBase,
		p_fx_kind: overrides.fxKind ?? "reference",
		p_provider: overrides.provider === undefined ? "r3-fixed-reference" : overrides.provider,
		p_quoted_at: QUOTED_AT,
		p_rate_date: RATE_DATE,
		p_fetched_at: FETCHED_AT,
		p_paid_by: overrides.paidBy ?? ready.owner.id,
		p_expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
		p_memo: "{}",
		p_usage_type: overrides.usageType ?? "shared",
		p_participant_ids: [...(overrides.participantIds ?? [ready.owner.id])],
		p_participant_amounts_minor: [...(overrides.participantAmountsMinor ?? [170_000])],
		p_idempotency_key: crypto.randomUUID(),
	};
}

describe("global trip currency contract", () => {
	const fixture = new GlobalTripFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	async function currencyState(tripId: string): Promise<CurrencyState> {
		const ready = fixture.ready();
		const expenses = await ready.admin
			.from("expenses")
			.select("*")
			.eq("trip_id", tripId)
			.order("id");
		expect(expenses.error).toBeNull();
		const expenseIds = (expenses.data ?? []).map((row) => row.id);
		const [trip, ledgers, participants] = await Promise.all([
			ready.admin.from("trips").select("*").eq("id", tripId).single(),
			expenseIds.length === 0
				? Promise.resolve({ data: [], error: null })
				: ready.admin.from("expense_currency_ledger").select("*").in("expense_id", expenseIds).order("expense_id"),
			expenseIds.length === 0
				? Promise.resolve({ data: [], error: null })
				: ready.admin.from("expense_participants").select("*").in("expense_id", expenseIds).order("id"),
		]);
		expect(trip.error).toBeNull();
		expect(ledgers.error).toBeNull();
		expect(participants.error).toBeNull();
		const participantIds = (participants.data ?? []).map((row) => row.id);
		const participantMinors = participantIds.length === 0
			? { data: [], error: null }
			: await ready.admin.from("expense_participant_minor").select("*").in("expense_participant_id", participantIds).order("expense_participant_id");
		expect(participantMinors.error).toBeNull();
		return {
			trip: trip.data,
			expenses: expenses.data,
			ledgers: ledgers.data,
			participants: participants.data,
			participantMinors: participantMinors.data,
		};
	}

	function eurRatePayload(fxToNewBase = 0.5): Record<string, unknown> {
		return {
			CHF: {
				fx_to_new_base: fxToNewBase,
				fx_kind: "reference",
				provider: "r3-reviewed-reference",
				quoted_at: QUOTED_AT,
				rate_date: RATE_DATE,
				fetched_at: FETCHED_AT,
			},
		};
	}

	async function createCaseTrip(baseCurrency = "KRW"): Promise<CaseTrip> {
		const ready = fixture.ready();
		const id = crypto.randomUUID();
		await fixture.trackTrip(id);
		const tripWrite = await ready.admin.from("trips").insert({
			id,
			title: `${ready.runId}-currency-${crypto.randomUUID()}`,
			start_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			end_date: GLOBAL_TRIP_TEST_DATA.trip.endDate,
			base_currency: baseCurrency,
			created_by: ready.owner.id,
		});
		expect(tripWrite.error).toBeNull();
		const roles = ["owner", "editor", "viewer"] as const;
		const members = [ready.owner, ready.editor, ready.viewer];
		const memberWrite = await ready.admin.from("trip_members").insert(
			members.map((actor, index) => ({
				trip_id: id,
				user_id: actor.id,
				role: roles[index],
				status: "accepted",
				joined_at: new Date().toISOString(),
			})),
		);
		expect(memberWrite.error).toBeNull();
		return { id, baseCurrency };
	}

	it("keeps missing FX in a separate draft and marks the total incomplete", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const key = crypto.randomUUID();
		const saved = await ready.editor.client.rpc("save_expense_currency_draft", {
			p_trip_id: trip.id,
			p_schedule_id: null,
			p_place_id: null,
			p_title: `missing-fx-${crypto.randomUUID()}`,
			p_original_amount_minor: 12_345,
			p_original_currency: "CHF",
			p_paid_by: ready.owner.id,
			p_expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			p_memo: "{}",
			p_usage_type: "shared",
			p_participant_ids: [ready.owner.id, ready.editor.id],
			p_idempotency_key: key,
		});
		expect(saved.error).toBeNull();
		const draftId = requireUuid(saved.data);
		const [summary, draft, expenses] = await Promise.all([
			ready.owner.client.rpc("trip_currency_summary", { p_trip_id: trip.id }),
			ready.admin.from("expense_currency_drafts").select("id,total_amount_minor,currency,idempotency_key").eq("id", draftId).single(),
			ready.admin.from("expenses").select("id").eq("trip_id", trip.id),
		]);
		expect(summary.error).toBeNull();
		expect(summary.data).toEqual([{ base_currency: "KRW", confirmed_total_minor: 0, draft_count: 1, is_complete: false }]);
		expect(draft.error).toBeNull();
		expect(draft.data).toEqual({ id: draftId, total_amount_minor: 12_345, currency: "CHF", idempotency_key: key });
		expect(expenses.error).toBeNull();
		expect(expenses.data).toEqual([]);
	});

	it("keeps legacy originals numerically stable without invented provenance", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const expenseId = crypto.randomUUID();
		const participantId = crypto.randomUUID();
		const expenseWrite = await ready.owner.client.from("expenses").insert({
			id: expenseId, trip_id: trip.id, title: `legacy-${crypto.randomUUID()}`,
			total_amount: 1.23, currency: "KRW", fx_rate: 1, paid_by: ready.owner.id,
			split_type: "equal", expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			created_by: ready.owner.id, usage_type: "shared", memo: "{}",
		});
		expect(expenseWrite.error).toBeNull();
		const participantWrite = await ready.owner.client.from("expense_participants").insert({
			id: participantId, expense_id: expenseId, user_id: ready.owner.id, amount: 1.23, is_settled: false,
		});
		expect(participantWrite.error).toBeNull();
		const before = await ready.admin.from("expenses").select("total_amount,currency,fx_rate,amount_base").eq("id", expenseId).single();
		expect(before.data).toEqual({ total_amount: 1.23, currency: "KRW", fx_rate: 1, amount_base: 1.23 });
		const renamed = await ready.owner.client.from("expenses").update({ title: `renamed-${crypto.randomUUID()}` }).eq("id", expenseId);
		expect(renamed.error).toBeNull();
		const [after, participant, ledger] = await Promise.all([
			ready.admin.from("expenses").select("total_amount,currency,fx_rate,amount_base").eq("id", expenseId).single(),
			ready.admin.from("expense_participants").select("amount").eq("id", participantId).single(),
			ready.admin.from("expense_currency_ledger").select("expense_id").eq("expense_id", expenseId).maybeSingle(),
		]);
		expect(after.error).toBeNull();
		expect(after.data).toEqual(before.data);
		expect(participant.data?.amount).toBe(1.23);
		expect(ledger.error).toBeNull();
		expect(ledger.data).toBeNull();
	});

	it("snapshots CHF, EUR, and GBP provenance, totaling 490000 KRW with UUID-order shares", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const participantIds = [ready.owner.id, ready.editor.id, ready.viewer.id].sort();
		const scenarios = [
			{ currency: "CHF", original: 10_000, base: 170_000, rate: 1_700, splits: [56_667, 56_667, 56_666] },
			{ currency: "EUR", original: 10_000, base: 160_000, rate: 1_600, splits: [53_334, 53_333, 53_333] },
			{ currency: "GBP", original: 10_000, base: 160_000, rate: 1_600, splits: [53_333, 53_333, 53_334] },
		] as const;
		const expenseIds: string[] = [];
		for (const scenario of scenarios) {
			const result = await ready.editor.client.rpc("create_expense_v2", v2Payload(trip, ready, {
				originalAmountMinor: scenario.original, originalCurrency: scenario.currency,
				baseAmountMinor: scenario.base, fxToBase: scenario.rate,
				participantIds, participantAmountsMinor: scenario.splits,
			}));
			expect(result.error).toBeNull();
			expenseIds.push(requireUuid(result.data));
		}
		const [ledgers, participants, summary] = await Promise.all([
			ready.admin.from("expense_currency_ledger").select("expense_id,original_currency,base_currency,base_amount_minor,fx_kind,provider,quoted_at,rate_date,fetched_at").in("expense_id", expenseIds),
			ready.admin.from("expense_participants").select("id,user_id,expense_id").in("expense_id", expenseIds),
			ready.owner.client.rpc("trip_currency_summary", { p_trip_id: trip.id }),
		]);
		expect(ledgers.error).toBeNull();
		expect(ledgers.data).toHaveLength(3);
		for (const currency of GLOBAL_TRIP_TEST_DATA.currency.originals) {
			const ledger = ledgers.data?.find((row) => row.original_currency === currency);
			expect(ledger).toMatchObject({
				base_currency: "KRW", fx_kind: "reference", provider: "r3-fixed-reference",
				rate_date: RATE_DATE,
			});
			expectSameInstant(ledger?.quoted_at, QUOTED_AT);
			expectSameInstant(ledger?.fetched_at, FETCHED_AT);
		}
		const participantRows = participants.data ?? [];
		const minors = await ready.admin.from("expense_participant_minor").select("expense_participant_id,amount_minor").in("expense_participant_id", participantRows.map((row) => row.id));
		const userByParticipantId = new Map(participantRows.map((row) => [row.id, row.user_id]));
		const totalsByUser = new Map(participantIds.map((id) => [id, 0]));
		for (const row of minors.data ?? []) {
			const userId = userByParticipantId.get(row.expense_participant_id);
			if (userId !== undefined) totalsByUser.set(userId, (totalsByUser.get(userId) ?? 0) + row.amount_minor);
		}
		expect(participantIds.map((id) => totalsByUser.get(id))).toEqual(GLOBAL_TRIP_TEST_DATA.currency.equalSplitMinor);
		expect(summary.data).toEqual([{ base_currency: "KRW", confirmed_total_minor: 490_000, draft_count: 0, is_complete: true }]);
	});

	it("denies missing and zero FX while accepting proven foreign parity one", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const before = await ready.admin.from("expenses").select("id").eq("trip_id", trip.id);
		const [missing, zero] = await Promise.all([
			ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, { baseAmountMinor: null, fxToBase: null })),
			ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, { baseAmountMinor: 0, fxToBase: 0 })),
		]);
		requireError(missing.error);
		requireError(zero.error);
		const afterDenied = await ready.admin.from("expenses").select("id").eq("trip_id", trip.id);
		expect(afterDenied.data).toEqual(before.data);
		const parity = await ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, {
			originalCurrency: "EUR", originalAmountMinor: 10_000, baseAmountMinor: 100,
			fxToBase: 1, participantAmountsMinor: [100],
		}));
		expect(parity.error).toBeNull();
		const ledger = await ready.admin.from("expense_currency_ledger").select("fx_to_base,fx_kind,provider").eq("expense_id", requireUuid(parity.data)).single();
		expect(ledger.data).toEqual({ fx_to_base: 1, fx_kind: "reference", provider: "r3-fixed-reference" });
	});

	it("uses minor exponents and half-away rounding, preserving finalized KWD 0.001", async () => {
		const ready = fixture.ready();
		const kwdTrip = await createCaseTrip("KWD");
		const saved = await ready.owner.client.rpc("save_expense_currency_draft", {
			p_trip_id: kwdTrip.id, p_schedule_id: null, p_place_id: null,
			p_title: `kwd-${crypto.randomUUID()}`, p_original_amount_minor: 1,
			p_original_currency: "KWD", p_paid_by: ready.owner.id,
			p_expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate, p_memo: "{}",
			p_usage_type: "shared", p_participant_ids: [ready.owner.id], p_idempotency_key: crypto.randomUUID(),
		});
		expect(saved.error).toBeNull();
		const finalized = await ready.owner.client.rpc("finalize_expense_currency_draft", {
			p_draft_id: requireUuid(saved.data), p_base_amount_minor: 1, p_fx_to_base: 1,
			p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null,
			p_rate_date: null, p_fetched_at: null, p_participant_amounts_minor: [1],
		});
		expect(finalized.error).toBeNull();
		const expenseId = requireUuid(finalized.data);
		const [parent, ledger, participant] = await Promise.all([
			ready.admin.from("expenses").select("total_amount,currency,fx_rate,amount_base").eq("id", expenseId).single(),
			ready.admin.from("expense_currency_ledger").select("original_amount_minor,original_currency,base_amount_minor,base_currency,fx_to_base,fx_kind").eq("expense_id", expenseId).single(),
			ready.admin.from("expense_participants").select("id,user_id,amount").eq("expense_id", expenseId).single(),
		]);
		expect(parent.data).toEqual({ total_amount: 0.001, currency: "KWD", fx_rate: 1, amount_base: 0.001 });
		expect(ledger.data).toEqual({ original_amount_minor: 1, original_currency: "KWD", base_amount_minor: 1, base_currency: "KWD", fx_to_base: 1, fx_kind: "same_currency" });
		const participantId = requireUuid(participant.data?.id);
		const minor = await ready.admin.from("expense_participant_minor").select("amount_minor").eq("expense_participant_id", participantId).single();
		expect(minor.data?.amount_minor).toBe(1);
		const [parentEdit, participantEdit] = await Promise.all([
			ready.owner.client.from("expenses").update({ total_amount: 0.002 }).eq("id", expenseId),
			ready.owner.client.from("expense_participants").update({ amount: 0.002 }).eq("id", participantId),
		]);
		expect(requireError(parentEdit.error).message).toContain("expense_v2_rpc_required");
		expect(requireError(participantEdit.error).message).toContain("expense_v2_rpc_required");
		const [parentAfter, ledgerAfter, participantAfter, minorAfter] = await Promise.all([
			ready.admin.from("expenses").select("total_amount,currency,fx_rate,amount_base").eq("id", expenseId).single(),
			ready.admin.from("expense_currency_ledger").select("original_amount_minor,original_currency,base_amount_minor,base_currency,fx_to_base,fx_kind").eq("expense_id", expenseId).single(),
			ready.admin.from("expense_participants").select("id,user_id,amount").eq("id", participantId).single(),
			ready.admin.from("expense_participant_minor").select("amount_minor").eq("expense_participant_id", participantId).single(),
		]);
		expect(parentAfter.data).toEqual(parent.data);
		expect(ledgerAfter.data).toEqual(ledger.data);
		expect(participantAfter.data).toEqual(participant.data);
		expect(minorAfter.data).toEqual(minor.data);
		const krwTrip = await createCaseTrip();
		const rounded = await ready.owner.client.rpc("create_expense_v2", v2Payload(krwTrip, ready, {
			originalCurrency: "KWD", originalAmountMinor: 1, baseAmountMinor: 1,
			fxToBase: 500, participantAmountsMinor: [1],
		}));
		expect(rounded.error).toBeNull();
		const roundedLedger = await ready.admin.from("expense_currency_ledger").select("base_amount_minor").eq("expense_id", requireUuid(rounded.data)).single();
		expect(roundedLedger.data?.base_amount_minor).toBe(1);
	});

	it("rolls back malformed provenance, private, outsider, and cross-trip requests", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const before = await ready.admin.from("expenses").select("id").eq("trip_id", trip.id);
		const results = await Promise.all([
			ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, { provider: null })),
			ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, { usageType: "private" })),
			ready.outsider.client.rpc("create_expense_v2", v2Payload(trip, ready)),
			ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, { paidBy: ready.outsider.id })),
		]);
		for (const result of results) requireError(result.error);
		const after = await ready.admin.from("expenses").select("id").eq("trip_id", trip.id);
		expect(after.data).toEqual(before.data);
	});

	it("previews and atomically applies reviewed conversion with deterministic shares and an idempotent retry", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const participantIds = [ready.owner.id, ready.editor.id, ready.viewer.id].sort();
		const created = await ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, {
			originalAmountMinor: 10_000,
			originalCurrency: "CHF",
			baseAmountMinor: 170_000,
			fxToBase: 1_700,
			participantIds,
			participantAmountsMinor: [56_667, 56_667, 56_666],
		}));
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const before = await currencyState(trip.id);

		const [editorPreview, outsiderPreview, partialPreview] = await Promise.all([
			ready.editor.client.rpc("preview_trip_base_currency_change", {
				p_trip_id: trip.id, p_new_base_currency: "EUR", p_rates: eurRatePayload(),
			}),
			ready.outsider.client.rpc("preview_trip_base_currency_change", {
				p_trip_id: trip.id, p_new_base_currency: "EUR", p_rates: eurRatePayload(),
			}),
			ready.owner.client.rpc("preview_trip_base_currency_change", {
				p_trip_id: trip.id, p_new_base_currency: "EUR", p_rates: {},
			}),
		]);
		requireError(editorPreview.error);
		requireError(outsiderPreview.error);
		requireError(partialPreview.error);
		expect(await currencyState(trip.id)).toEqual(before);

		const preview = await ready.owner.client.rpc("preview_trip_base_currency_change", {
			p_trip_id: trip.id,
			p_new_base_currency: "EUR",
			p_rates: eurRatePayload(),
		});
		expect(preview.error).toBeNull();
		const reviewId = requireUuid(preview.data);
		const [review, expenseReview, participantReviews] = await Promise.all([
			ready.owner.client.from("base_currency_change_reviews")
				.select("id,trip_id,old_base_currency,new_base_currency,status,created_by")
				.eq("id", reviewId).single(),
			ready.owner.client.from("base_currency_change_review_expenses")
				.select("expense_id,original_amount_minor,original_currency,old_base_amount_minor,new_base_amount_minor,old_fx_to_base,new_fx_to_base,old_fx_kind,new_fx_kind,old_provider,new_provider")
				.eq("review_id", reviewId).single(),
			ready.owner.client.from("base_currency_change_review_participants")
				.select("expense_participant_id,user_id,old_amount_minor,new_amount_minor")
				.eq("review_id", reviewId).order("user_id"),
		]);
		expect(review.error).toBeNull();
		expect(review.data).toEqual({
			id: reviewId, trip_id: trip.id, old_base_currency: "KRW",
			new_base_currency: "EUR", status: "pending", created_by: ready.owner.id,
		});
		expect(expenseReview.error).toBeNull();
		expect(expenseReview.data).toEqual({
			expense_id: expenseId,
			original_amount_minor: 10_000,
			original_currency: "CHF",
			old_base_amount_minor: 170_000,
			new_base_amount_minor: 5_000,
			old_fx_to_base: 1_700,
			new_fx_to_base: 0.5,
			old_fx_kind: "reference",
			new_fx_kind: "reference",
			old_provider: "r3-fixed-reference",
			new_provider: "r3-reviewed-reference",
		});
		expect(participantReviews.error).toBeNull();
		expect((participantReviews.data ?? []).map((row) => ({
			user_id: row.user_id,
			old_amount_minor: row.old_amount_minor,
			new_amount_minor: row.new_amount_minor,
		}))).toEqual(participantIds.map((userId, index) => ({
			user_id: userId,
			old_amount_minor: [56_667, 56_667, 56_666][index],
			new_amount_minor: [1_667, 1_667, 1_666][index],
		})));

		const [editorApply, outsiderApply] = await Promise.all([
			ready.editor.client.rpc("apply_trip_base_currency_change", { p_review_id: reviewId }),
			ready.outsider.client.rpc("apply_trip_base_currency_change", { p_review_id: reviewId }),
		]);
		requireError(editorApply.error);
		requireError(outsiderApply.error);
		expect(await currencyState(trip.id)).toEqual(before);

		const applied = await ready.owner.client.rpc("apply_trip_base_currency_change", { p_review_id: reviewId });
		expect(applied.error).toBeNull();
		expect(applied.data).toBe(true);
		const retried = await ready.owner.client.rpc("apply_trip_base_currency_change", { p_review_id: reviewId });
		expect(retried.error).toBeNull();
		expect(retried.data).toBe(true);

		const [tripAfter, expenseAfter, ledgerAfter, participantsAfter] = await Promise.all([
			ready.admin.from("trips").select("base_currency").eq("id", trip.id).single(),
			ready.admin.from("expenses").select("total_amount,currency,fx_rate,amount_base").eq("id", expenseId).single(),
			ready.admin.from("expense_currency_ledger")
				.select("original_amount_minor,original_currency,base_amount_minor,base_currency,fx_to_base,fx_kind,provider,quoted_at,rate_date,fetched_at")
				.eq("expense_id", expenseId).single(),
			ready.admin.from("expense_participants").select("id,user_id,amount").eq("expense_id", expenseId).order("user_id"),
		]);
		expect(tripAfter.data).toEqual({ base_currency: "EUR" });
		expect(expenseAfter.data).toEqual({ total_amount: 100, currency: "CHF", fx_rate: 0.5, amount_base: 50 });
		expect(ledgerAfter.data).toMatchObject({
			original_amount_minor: 10_000, original_currency: "CHF",
			base_amount_minor: 5_000, base_currency: "EUR", fx_to_base: 0.5,
			fx_kind: "reference", provider: "r3-reviewed-reference", rate_date: RATE_DATE,
		});
		expectSameInstant(ledgerAfter.data?.quoted_at, QUOTED_AT);
		expectSameInstant(ledgerAfter.data?.fetched_at, FETCHED_AT);
		const participantRows = participantsAfter.data ?? [];
		const participantMinorRows = await ready.admin.from("expense_participant_minor")
			.select("expense_participant_id,amount_minor")
			.in("expense_participant_id", participantRows.map((row) => row.id));
		const minorById = new Map((participantMinorRows.data ?? []).map((row) => [row.expense_participant_id, row.amount_minor]));
		expect(participantRows.map((row) => ({ userId: row.user_id, amount: row.amount, minor: minorById.get(row.id) }))).toEqual(
			participantIds.map((userId, index) => ({
				userId, amount: [16.67, 16.67, 16.66][index], minor: [1_667, 1_667, 1_666][index],
			})),
		);
	});

	it("preserves an explicit unequal split proportionally with deterministic remainder allocation", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const participantIds = [ready.owner.id, ready.editor.id, ready.viewer.id].sort();
		const created = await ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready, {
			originalAmountMinor: 10_000,
			originalCurrency: "CHF",
			baseAmountMinor: 170_000,
			fxToBase: 1_700,
			participantIds,
			participantAmountsMinor: [119_000, 34_000, 17_000],
		}));
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const preview = await ready.owner.client.rpc("preview_trip_base_currency_change", {
			p_trip_id: trip.id,
			p_new_base_currency: "EUR",
			p_rates: eurRatePayload(0.5001),
		});
		expect(preview.error).toBeNull();
		const reviewId = requireUuid(preview.data);
		const [expenseReview, participantReviews] = await Promise.all([
			ready.owner.client.from("base_currency_change_review_expenses")
				.select("expense_id,old_base_amount_minor,new_base_amount_minor")
				.eq("review_id", reviewId).single(),
			ready.owner.client.from("base_currency_change_review_participants")
				.select("user_id,old_amount_minor,new_amount_minor")
				.eq("review_id", reviewId).order("user_id"),
		]);
		expect(expenseReview.error).toBeNull();
		expect(participantReviews.error).toBeNull();
		expect(expenseReview.data).toEqual({
			expense_id: expenseId, old_base_amount_minor: 170_000, new_base_amount_minor: 5_001,
		});
		expect(participantReviews.data).toEqual(participantIds.map((userId, index) => ({
			user_id: userId,
			old_amount_minor: [119_000, 34_000, 17_000][index],
			new_amount_minor: [3_501, 1_000, 500][index],
		})));
		const applied = await ready.owner.client.rpc("apply_trip_base_currency_change", { p_review_id: reviewId });
		expect(applied.error).toBeNull();
		expect(applied.data).toBe(true);
		const participantRows = await ready.admin.from("expense_participants")
			.select("id,user_id,amount").eq("expense_id", expenseId).order("user_id");
		const minorRows = await ready.admin.from("expense_participant_minor")
			.select("expense_participant_id,amount_minor")
			.in("expense_participant_id", (participantRows.data ?? []).map((row) => row.id));
		expect(participantRows.error).toBeNull();
		expect(minorRows.error).toBeNull();
		const minorById = new Map((minorRows.data ?? []).map((row) => [row.expense_participant_id, row.amount_minor]));
		expect((participantRows.data ?? []).map((row) => ({
			user_id: row.user_id, amount: row.amount, amount_minor: minorById.get(row.id),
		}))).toEqual(participantIds.map((userId, index) => ({
			user_id: userId,
			amount: [35.01, 10, 5][index],
			amount_minor: [3_501, 1_000, 500][index],
		})));
	});

	it("rejects a stale review after an explicit expense edit without changing any currency values", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const created = await ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready));
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const preview = await ready.owner.client.rpc("preview_trip_base_currency_change", {
			p_trip_id: trip.id, p_new_base_currency: "EUR", p_rates: eurRatePayload(),
		});
		expect(preview.error).toBeNull();
		const edited = await ready.owner.client.from("expenses")
			.update({ title: `stale-edit-${crypto.randomUUID()}` })
			.eq("id", expenseId);
		expect(edited.error).toBeNull();
		const afterEdit = await currencyState(trip.id);
		const applied = await ready.owner.client.rpc("apply_trip_base_currency_change", {
			p_review_id: requireUuid(preview.data),
		});
		expect(requireError(applied.error).message).toContain("base_currency_review_stale");
		expect(await currencyState(trip.id)).toEqual(afterEdit);
	});

	it("records legacy expenses as needing manual review and refuses to apply them atomically", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const expenseId = crypto.randomUUID();
		const participantId = crypto.randomUUID();
		const expenseWrite = await ready.owner.client.from("expenses").insert({
			id: expenseId, trip_id: trip.id, title: `legacy-review-${crypto.randomUUID()}`,
			total_amount: 12.34, currency: "CHF", fx_rate: 1_700, paid_by: ready.owner.id,
			split_type: "equal", expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			created_by: ready.owner.id, usage_type: "shared", memo: "{}",
		});
		expect(expenseWrite.error).toBeNull();
		const participantWrite = await ready.owner.client.from("expense_participants").insert({
			id: participantId, expense_id: expenseId, user_id: ready.owner.id,
			amount: 20_978, is_settled: false,
		});
		expect(participantWrite.error).toBeNull();
		const before = await currencyState(trip.id);
		const preview = await ready.owner.client.rpc("preview_trip_base_currency_change", {
			p_trip_id: trip.id, p_new_base_currency: "EUR", p_rates: {},
		});
		expect(preview.error).toBeNull();
		const reviewId = requireUuid(preview.data);
		const review = await ready.owner.client.from("base_currency_change_reviews")
			.select("status").eq("id", reviewId).single();
		expect(review.data).toEqual({ status: "needs_manual_review" });
		const applied = await ready.owner.client.rpc("apply_trip_base_currency_change", { p_review_id: reviewId });
		expect(requireError(applied.error).message).toContain("base_currency_review_needs_manual_review");
		expect(await currencyState(trip.id)).toEqual(before);
	});

	it("blocks direct base conversion and keeps conversion reviews private", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const created = await ready.owner.client.rpc("create_expense_v2", v2Payload(trip, ready));
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const ledgerBefore = await ready.admin.from("expense_currency_ledger").select("base_amount_minor,base_currency,fx_to_base,fx_kind,provider,quoted_at,rate_date,fetched_at").eq("expense_id", expenseId).single();
		const direct = await ready.owner.client.from("trips").update({ base_currency: "EUR" }).eq("id", trip.id);
		requireError(direct.error);
		const outsiderReviews = await ready.outsider.client.from("base_currency_change_reviews").select("id").eq("trip_id", trip.id);
		expect(outsiderReviews.error).toBeNull();
		expect(outsiderReviews.data).toEqual([]);
		const [tripAfter, ledgerAfter] = await Promise.all([
			ready.admin.from("trips").select("base_currency").eq("id", trip.id).single(),
			ready.admin.from("expense_currency_ledger").select("base_amount_minor,base_currency,fx_to_base,fx_kind,provider,quoted_at,rate_date,fetched_at").eq("expense_id", expenseId).single(),
		]);
		expect(tripAfter.data?.base_currency).toBe("KRW");
		expect(ledgerAfter.data).toEqual(ledgerBefore.data);
	});
});
