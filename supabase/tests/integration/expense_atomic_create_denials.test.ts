import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	atomicExpenseRequest,
	createAtomicExpense,
} from "./expense_atomic_create_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 11 atomic public expense input denials", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("rejects malformed duplicate nonmember cross-trip and private-marker inputs", async () => {
		// Given
		const ready = fixture.ready();
		const foreignTripId = crypto.randomUUID();
		const foreignScheduleId = crypto.randomUUID();
		await fixture.trackExtraTrip(foreignTripId);
		const foreignTrip = await ready.admin.from("trips").insert({
			id: foreignTripId,
			title: crypto.randomUUID(),
			start_date: "2026-07-16",
			end_date: "2026-07-17",
			base_currency: "KRW",
			created_by: ready.bId,
		});
		expect(foreignTrip.error).toBeNull();
		const foreignSchedule = await ready.admin.from("schedules").insert({
			id: foreignScheduleId,
			trip_id: foreignTripId,
			title: crypto.randomUUID(),
			start_at: "2026-07-16T00:00:00.000Z",
			created_by: ready.bId,
		});
		expect(foreignSchedule.error).toBeNull();
		const titles = [
			crypto.randomUUID(),
			crypto.randomUUID(),
			crypto.randomUUID(),
			crypto.randomUUID(),
			crypto.randomUUID(),
		] as const;

		// When
		const mutations = await Promise.all([
			createAtomicExpense(
				ready.a,
				atomicExpenseRequest(ready, {
					scheduleId: null,
					title: titles[0],
					totalAmount: 1,
					currency: "KRW",
					fxRate: 1,
					paidBy: ready.aId,
					expenseDate: "2026-07-16",
					memo: "{}",
					usageType: "individual",
					participants: [
						{ user_id: ready.aId, amount: "wrong", is_settled: false },
					],
				}),
			),
			createAtomicExpense(
				ready.a,
				atomicExpenseRequest(ready, {
					scheduleId: null,
					title: titles[1],
					totalAmount: 1,
					currency: "KRW",
					fxRate: 1,
					paidBy: ready.aId,
					expenseDate: "2026-07-16",
					memo: "{}",
					usageType: "individual",
					participants: [
						{ user_id: ready.aId, amount: 1, is_settled: false },
						{ user_id: ready.aId, amount: 1, is_settled: false },
					],
				}),
			),
			createAtomicExpense(
				ready.a,
				atomicExpenseRequest(ready, {
					scheduleId: null,
					title: titles[2],
					totalAmount: 1,
					currency: "KRW",
					fxRate: 1,
					paidBy: ready.aId,
					expenseDate: "2026-07-16",
					memo: "{}",
					usageType: "individual",
					participants: [
						{ user_id: ready.nonmemberId, amount: 1, is_settled: false },
					],
				}),
			),
			createAtomicExpense(
				ready.a,
				atomicExpenseRequest(ready, {
					scheduleId: foreignScheduleId,
					title: titles[3],
					totalAmount: 1,
					currency: "KRW",
					fxRate: 1,
					paidBy: ready.aId,
					expenseDate: "2026-07-16",
					memo: "{}",
					usageType: "individual",
					participants: [],
				}),
			),
			createAtomicExpense(
				ready.a,
				atomicExpenseRequest(ready, {
					scheduleId: null,
					title: titles[4],
					totalAmount: 1,
					currency: "KRW",
					fxRate: 1,
					paidBy: ready.aId,
					expenseDate: "2026-07-16",
					memo: JSON.stringify({
						usageType: "private",
						paymentType: "private",
						isDeposit: false,
						isRequest: false,
					}),
					usageType: "individual",
					participants: [],
				}),
			),
		]);

		// Then
		expect(mutations.every((mutation) => mutation.error !== null)).toBeTrue();
		const residues = await ready.admin
			.from("expenses")
			.select("id")
			.in("title", [...titles]);
		expect(residues.error).toBeNull();
		expect(residues.data).toEqual([]);
	});
});
