import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	ContractUnavailableError,
	requireCanonicalSchema,
	requireSeed,
	seedPrivateExpense,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 private expense invariants", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it.each([
		{
			name: "payer differs from creator",
			usage: "individual",
			memo: {},
			payer: "b",
		},
		{
			name: "usage is settlement-included",
			usage: "shared",
			memo: {},
			payer: "a",
		},
		{
			name: "memo marks a deposit",
			usage: "individual",
			memo: { isDeposit: true },
			payer: "a",
		},
		{
			name: "memo marks a request",
			usage: "individual",
			memo: { isRequest: true },
			payer: "a",
		},
		{
			name: "memo marks common funds",
			usage: "individual",
			memo: { payerType: "shared" },
			payer: "a",
		},
	] as const)("rejects private insert when $name", async (invalid) => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const paidBy = invalid.payer === "a" ? ready.aId : ready.bId;

		// When
		const mutation = await ready.a.from("expenses").insert({
			id: crypto.randomUUID(),
			trip_id: ready.tripId,
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: paidBy,
			split_type: "equal",
			expense_date: "2026-01-01",
			created_by: ready.aId,
			usage_type: invalid.usage,
			visibility: "private",
			memo: JSON.stringify(invalid.memo),
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("denies participant insertion beneath a private parent", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.a.from("expense_participants").insert({
			expense_id: expenseId,
			user_id: ready.aId,
			amount: 1,
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("denies item insertion beneath a private parent", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.a.from("expense_items").insert({
			expense_id: expenseId,
			name: crypto.randomUUID(),
			amount: 1,
			quantity: 1,
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it.each([
		"paid_by",
		"usage_type",
		"deposit",
		"request",
		"common",
	] as const)("rejects safe-column update that invalidates private invariant through %s", async (variant) => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		let update:
			| { readonly paid_by: string }
			| { readonly usage_type: string }
			| { readonly memo: string };
		switch (variant) {
			case "paid_by":
				update = { paid_by: ready.bId };
				break;
			case "usage_type":
				update = { usage_type: "shared" };
				break;
			case "deposit":
				update = {
					memo: JSON.stringify({ usageType: "private", isDeposit: true }),
				};
				break;
			case "request":
				update = {
					memo: JSON.stringify({ usageType: "private", isRequest: true }),
				};
				break;
			case "common":
				update = {
					memo: JSON.stringify({ usageType: "private", payerType: "shared" }),
				};
				break;
			default: {
				const impossible: never = variant;
				throw new ContractUnavailableError(
					`invalid_update_variant_${String(impossible)}`,
				);
			}
		}

		// When
		const mutation = await ready.a
			.from("expenses")
			.update(update)
			.eq("id", expenseId);

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("rejects trip-to-private transition while a participant exists", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));
		const childWrite = await ready.a.from("expense_participants").insert({
			expense_id: expenseId,
			user_id: ready.aId,
			amount: 1,
		});
		expect(childWrite.error).toBeNull();

		// When
		const transition = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: expenseId,
			p_visibility: "private",
		});

		// Then
		expect(transition.error).not.toBeNull();
	});

	it("rejects trip-to-private transition while an item exists", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));
		const childWrite = await ready.a.from("expense_items").insert({
			expense_id: expenseId,
			name: crypto.randomUUID(),
			amount: 1,
			quantity: 1,
		});
		expect(childWrite.error).toBeNull();

		// When
		const transition = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: expenseId,
			p_visibility: "private",
		});

		// Then
		expect(transition.error).not.toBeNull();
	});

	it("rejects inconsistent receipt linkage before private transition", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));
		const otherExpenseId = requireSeed(await seedTripExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: otherExpenseId,
			image_url: crypto.randomUUID(),
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();

		// When
		const linkage = await ready.a
			.from("expenses")
			.update({ receipt_id: receiptId })
			.eq("id", expenseId);

		// Then
		expect(linkage.error).not.toBeNull();
	});
});
