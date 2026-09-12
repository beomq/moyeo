import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { PostgrestError } from "@supabase/supabase-js";
import {
	GLOBAL_TRIP_TEST_DATA,
	GlobalTripFixture,
	type ReadyGlobalTripFixture,
} from "./global_trip_test_support";

type CaseTrip = { readonly id: string };

type CurrencySummary = {
	readonly base_currency: string;
	readonly confirmed_total_minor: number;
	readonly draft_count: number;
	readonly is_complete: boolean;
};

function requireError(error: PostgrestError | null): PostgrestError {
	expect(error).not.toBeNull();
	if (error === null) throw new TypeError("expected_postgrest_error");
	return error;
}

function requireUuid(value: unknown): string {
	expect(typeof value).toBe("string");
	if (typeof value !== "string") throw new TypeError("expected_uuid");
	return value;
}

function expectSummary(
	data: unknown,
	expected: CurrencySummary,
): void {
	expect(data).toEqual([expected]);
}

describe("trip currency summary completeness", () => {
	const fixture = new GlobalTripFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	async function createCaseTrip(): Promise<CaseTrip> {
		const ready = fixture.ready();
		const id = crypto.randomUUID();
		await fixture.trackTrip(id);
		const tripWrite = await ready.admin.from("trips").insert({
			id,
			title: `${ready.runId}-currency-summary-${crypto.randomUUID()}`,
			start_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			end_date: GLOBAL_TRIP_TEST_DATA.trip.endDate,
			base_currency: "KRW",
			created_by: ready.owner.id,
		});
		expect(tripWrite.error).toBeNull();
		const membershipWrite = await ready.admin.from("trip_members").insert([
			{
				trip_id: id,
				user_id: ready.owner.id,
				role: "owner",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: id,
				user_id: ready.editor.id,
				role: "editor",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: id,
				user_id: ready.viewer.id,
				role: "viewer",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
		]);
		expect(membershipWrite.error).toBeNull();
		return { id };
	}

	async function createConfirmedExpense(
		trip: CaseTrip,
		ready: ReadyGlobalTripFixture,
		participantIds: readonly string[],
		participantAmountsMinor: readonly number[],
		baseAmountMinor = 100,
	): Promise<string> {
		const created = await ready.owner.client.rpc("create_expense_v2", {
			p_trip_id: trip.id,
			p_schedule_id: null,
			p_place_id: null,
			p_title: `summary-confirmed-${crypto.randomUUID()}`,
			p_original_amount_minor: baseAmountMinor,
			p_original_currency: "KRW",
			p_base_amount_minor: baseAmountMinor,
			p_fx_to_base: 1,
			p_fx_kind: "same_currency",
			p_provider: null,
			p_quoted_at: null,
			p_rate_date: null,
			p_fetched_at: null,
			p_paid_by: ready.owner.id,
			p_expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			p_memo: "{}",
			p_usage_type: "shared",
			p_participant_ids: [...participantIds],
			p_participant_amounts_minor: [...participantAmountsMinor],
			p_idempotency_key: crypto.randomUUID(),
		});
		expect(created.error).toBeNull();
		return requireUuid(created.data);
	}

	it("marks a stored trip-visible legacy expense without a ledger incomplete", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const expenseId = crypto.randomUUID();
		const participantId = crypto.randomUUID();
		const expenseWrite = await ready.owner.client.from("expenses").insert({
			id: expenseId,
			trip_id: trip.id,
			title: `summary-legacy-${crypto.randomUUID()}`,
			total_amount: 123,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.owner.id,
			split_type: "equal",
			expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			created_by: ready.owner.id,
			usage_type: "shared",
			memo: "{}",
		});
		expect(expenseWrite.error).toBeNull();
		const participantWrite = await ready.owner.client.from("expense_participants").insert({
			id: participantId,
			expense_id: expenseId,
			user_id: ready.owner.id,
			amount: 123,
			is_settled: false,
		});
		expect(participantWrite.error).toBeNull();

		const summary = await ready.owner.client.rpc("trip_currency_summary", {
			p_trip_id: trip.id,
		});
		expect(summary.error).toBeNull();
		expectSummary(summary.data, {
			base_currency: "KRW",
			confirmed_total_minor: 0,
			draft_count: 0,
			is_complete: false,
		});
		const [storedExpense, storedParticipant] = await Promise.all([
			ready.admin.from("expenses")
				.select("total_amount,currency,fx_rate,amount_base")
				.eq("id", expenseId).single(),
			ready.admin.from("expense_participants")
				.select("amount").eq("id", participantId).single(),
		]);
		expect(storedExpense.error).toBeNull();
		expect(storedExpense.data).toEqual({
			total_amount: 123,
			currency: "KRW",
			fx_rate: 1,
			amount_base: 123,
		});
		expect(storedParticipant.error).toBeNull();
		expect(storedParticipant.data).toEqual({ amount: 123 });
	});

	it("keeps the confirmed ledger total but becomes incomplete after lifecycle share removal", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const expenseId = await createConfirmedExpense(
			trip,
			ready,
			[ready.owner.id, ready.viewer.id],
			[50, 50],
		);
		const before = await ready.owner.client.rpc("trip_currency_summary", {
			p_trip_id: trip.id,
		});
		expect(before.error).toBeNull();
		expectSummary(before.data, {
			base_currency: "KRW",
			confirmed_total_minor: 100,
			draft_count: 0,
			is_complete: true,
		});

		const reconciled = await ready.admin.rpc("reconcile_account_erasure_expenses", {
			p_subject_id: ready.viewer.id,
		});
		expect(reconciled.error).toBeNull();
		expect(reconciled.data).toBe(true);
		const [summary, ledger, participants] = await Promise.all([
			ready.owner.client.rpc("trip_currency_summary", { p_trip_id: trip.id }),
			ready.admin.from("expense_currency_ledger")
				.select("base_amount_minor").eq("expense_id", expenseId).single(),
			ready.admin.from("expense_participants")
				.select("id,user_id").eq("expense_id", expenseId),
		]);
		expect(summary.error).toBeNull();
		expectSummary(summary.data, {
			base_currency: "KRW",
			confirmed_total_minor: 100,
			draft_count: 0,
			is_complete: false,
		});
		expect(ledger.error).toBeNull();
		expect(ledger.data).toEqual({ base_amount_minor: 100 });
		expect(participants.error).toBeNull();
		expect(participants.data).toHaveLength(1);
		const remainingParticipantId = requireUuid(participants.data?.[0]?.id);
		expect(participants.data?.[0]?.user_id).toBe(ready.owner.id);
		const remainingMinor = await ready.admin.from("expense_participant_minor")
			.select("amount_minor").eq("expense_participant_id", remainingParticipantId).single();
		expect(remainingMinor.error).toBeNull();
		expect(remainingMinor.data).toEqual({ amount_minor: 50 });
	});

	it("reports complete confirmed totals when every visible ledger and minor share agrees", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		await createConfirmedExpense(
			trip,
			ready,
			[ready.owner.id, ready.editor.id],
			[60, 40],
		);
		const summary = await ready.viewer.client.rpc("trip_currency_summary", {
			p_trip_id: trip.id,
		});
		expect(summary.error).toBeNull();
		expectSummary(summary.data, {
			base_currency: "KRW",
			confirmed_total_minor: 100,
			draft_count: 0,
			is_complete: true,
		});
	});

	it("does not expose private legacy history and rejects unauthorized callers", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const privateWrite = await ready.editor.client.from("expenses").insert({
			id: crypto.randomUUID(),
			trip_id: trip.id,
			title: `summary-private-${crypto.randomUUID()}`,
			total_amount: 777,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.editor.id,
			split_type: "equal",
			expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			created_by: ready.editor.id,
			usage_type: "individual",
			visibility: "private",
			memo: JSON.stringify({ payerType: "personal", usageType: "private" }),
		});
		expect(privateWrite.error).toBeNull();
		const [member, outsider, anonymous] = await Promise.all([
			ready.owner.client.rpc("trip_currency_summary", { p_trip_id: trip.id }),
			ready.outsider.client.rpc("trip_currency_summary", { p_trip_id: trip.id }),
			ready.anonymous.rpc("trip_currency_summary", { p_trip_id: trip.id }),
		]);
		expect(member.error).toBeNull();
		expectSummary(member.data, {
			base_currency: "KRW",
			confirmed_total_minor: 0,
			draft_count: 0,
			is_complete: true,
		});
		expect(requireError(outsider.error).message).toContain("trip_not_found");
		expect(requireError(anonymous.error).message).toContain("permission denied");
	});
});
