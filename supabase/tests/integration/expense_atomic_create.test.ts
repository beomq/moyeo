import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	atomicExpenseRequest,
	createAtomicExpense,
	requireAtomicExpenseId,
} from "./expense_atomic_create_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 11 atomic public expense creation", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("allows an accepted editor and preserves the exact participant batch", async () => {
		// Given
		const ready = fixture.ready();
		const request = atomicExpenseRequest(ready, {
			scheduleId: null,
			title: crypto.randomUUID(),
			totalAmount: 10,
			currency: "KRW",
			fxRate: 1,
			paidBy: ready.bId,
			expenseDate: "2026-07-16",
			memo: JSON.stringify({ payerType: "individual", isDeposit: false }),
			usageType: "individual",
			participants: [
				{ user_id: ready.aId, amount: 4.25, is_settled: true },
				{ user_id: ready.bId, amount: 5.75, is_settled: false },
			],
		});

		// When
		const mutation = await createAtomicExpense(ready.a, request);

		// Then
		expect(mutation.error).toBeNull();
		const expenseId = requireAtomicExpenseId(mutation.data);
		const [parent, participants] = await Promise.all([
			ready.admin
				.from("expenses")
				.select("created_by,visibility,paid_by,usage_type")
				.eq("id", expenseId)
				.single(),
			ready.admin
				.from("expense_participants")
				.select("user_id,amount,is_settled")
				.eq("expense_id", expenseId),
		]);
		expect(parent.error).toBeNull();
		expect(parent.data?.created_by).toBe(ready.aId);
		expect(parent.data?.visibility).toBe("trip");
		expect(parent.data?.paid_by).toBe(ready.bId);
		expect(parent.data?.usage_type).toBe("individual");
		expect(participants.error).toBeNull();
		expect(participants.data).toHaveLength(2);
		expect(participants.data).toEqual(
			expect.arrayContaining([
				{ user_id: ready.aId, amount: 4.25, is_settled: true },
				{ user_id: ready.bId, amount: 5.75, is_settled: false },
			]),
		);
	});

	it("allows an accepted owner to create an empty public batch", async () => {
		// Given
		const ready = fixture.ready();
		const request = atomicExpenseRequest(ready, {
			scheduleId: null,
			title: crypto.randomUUID(),
			totalAmount: 1,
			currency: "KRW",
			fxRate: 1,
			paidBy: ready.bId,
			expenseDate: "2026-07-16",
			memo: "{}",
			usageType: "individual",
			participants: [],
		});

		// When
		const mutation = await createAtomicExpense(ready.b, request);

		// Then
		expect(mutation.error).toBeNull();
		expect(typeof mutation.data).toBe("string");
	});

	it("denies viewer, nonmember, and anonymous callers", async () => {
		// Given
		const ready = fixture.ready();
		const request = atomicExpenseRequest(ready, {
			scheduleId: null,
			title: crypto.randomUUID(),
			totalAmount: 1,
			currency: "KRW",
			fxRate: 1,
			paidBy: ready.aId,
			expenseDate: "2026-07-16",
			memo: "{}",
			usageType: "individual",
			participants: [],
		});

		// When
		const mutations = await Promise.all([
			createAtomicExpense(ready.c, request),
			createAtomicExpense(ready.nonmember, request),
			createAtomicExpense(ready.anonymous, request),
		]);

		// Then
		expect(mutations.map((mutation) => mutation.error !== null)).toEqual([
			true,
			true,
			true,
		]);
	});
});
