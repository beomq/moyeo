import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedDepositRequest,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 deposit memo mutation boundary", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("denies direct request-status memo transitions outside the deposit RPC", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));

		// When
		const mutation = await ready.b
			.from("expenses")
			.update({
				memo: JSON.stringify({
					payerType: "shared",
					isDeposit: true,
					isRequest: true,
					requestStatus: "sent",
				}),
			})
			.eq("id", expenseId)
			.select("id");
		const persisted = await ready.b
			.from("expenses")
			.select("memo")
			.eq("id", expenseId)
			.single();

		// Then
		expect(mutation.error).not.toBeNull();
		expect(JSON.parse(persisted.data?.memo ?? "{}").requestStatus).toBe(
			"pending",
		);
	});

	it("fails a malformed deposit memo closed without a JSON parser error", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));

		// When
		const mutation = await ready.b
			.from("expenses")
			.update({ memo: "{" })
			.eq("id", expenseId)
			.select("id");

		// Then
		expect(mutation.error).not.toBeNull();
		expect(mutation.error?.code).not.toBe("22P02");
	});

	it("preserves ordinary trip-expense note updates", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));

		// When
		const mutation = await ready.a
			.from("expenses")
			.update({ memo: JSON.stringify({ note: crypto.randomUUID() }) })
			.eq("id", expenseId)
			.select("id");

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data).toHaveLength(1);
	});
});
