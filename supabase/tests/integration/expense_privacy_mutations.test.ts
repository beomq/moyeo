import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireCanonicalSchema,
	requireSeed,
	seedPrivateExpense,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 canonical mutation authorization", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("denies forged creator identity on insert", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);

		// When
		const mutation = await ready.a.from("expenses").insert({
			id: crypto.randomUUID(),
			trip_id: ready.tripId,
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.aId,
			split_type: "equal",
			expense_date: "2026-01-01",
			created_by: ready.bId,
			usage_type: "individual",
			visibility: "trip",
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it.each([
		"created_by",
		"trip_id",
		"visibility",
	] as const)("denies direct sensitive PATCH of %s", async (column) => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const replacement =
			column === "visibility" ? "private" : crypto.randomUUID();

		// When
		const mutation = await ready.a
			.from("expenses")
			.update({ [column]: replacement })
			.eq("id", ready.webIndividualExpenseId);

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("denies a direct sensitive-column upsert", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);

		// When
		const mutation = await ready.a.from("expenses").upsert({
			id: ready.webIndividualExpenseId,
			trip_id: crypto.randomUUID(),
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.aId,
			split_type: "equal",
			expense_date: "2026-01-01",
			created_by: ready.bId,
			usage_type: "individual",
			visibility: "private",
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("allows only the creator RPC to transition trip visibility to private", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));

		// When
		const transition = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: expenseId,
			p_visibility: "private",
		});

		// Then
		expect(transition.error).toBeNull();
	});

	it("denies the trip owner visibility RPC for A expense", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));

		// When
		const transition = await ready.b.rpc("set_expense_visibility", {
			p_expense_id: expenseId,
			p_visibility: "private",
		});

		// Then
		expect(transition.error).not.toBeNull();
	});

	it("allows the creator RPC to transition private back to trip", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const transition = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: expenseId,
			p_visibility: "trip",
		});

		// Then
		expect(transition.error).toBeNull();
	});

	it("rejects a malformed visibility RPC value", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));

		// When
		const transition = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: expenseId,
			p_visibility: "hidden",
		});

		// Then
		expect(transition.error).not.toBeNull();
	});

	it("denies a zero-row visibility transition without reporting success", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);

		// When
		const transition = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: crypto.randomUUID(),
			p_visibility: "private",
		});

		// Then
		expect(transition.error).not.toBeNull();
	});
});
