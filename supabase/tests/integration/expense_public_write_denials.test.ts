import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireCanonicalSchema,
	requireSeed,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 public expense nonmember write denial", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("denies nonmember and anon public expense insert", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const baseRow = {
			trip_id: ready.tripId,
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.aId,
			split_type: "equal",
			expense_date: "2026-01-01",
			usage_type: "individual",
			visibility: "trip",
		};

		// When
		const mutations = await Promise.all([
			ready.nonmember
				.from("expenses")
				.insert({
					...baseRow,
					id: crypto.randomUUID(),
					created_by: ready.nonmemberId,
				})
				.select("id"),
			ready.anonymous
				.from("expenses")
				.insert({ ...baseRow, id: crypto.randomUUID(), created_by: ready.aId })
				.select("id"),
		]);

		// Then
		expect(
			mutations.map(
				(mutation) => mutation.error !== null || mutation.data?.length === 0,
			),
		).toEqual([true, true]);
	});

	it("denies nonmember and anon public expense update", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));

		// When
		const mutations = await Promise.all([
			ready.nonmember
				.from("expenses")
				.update({ memo: JSON.stringify({ note: crypto.randomUUID() }) })
				.eq("id", expenseId)
				.select("id"),
			ready.anonymous
				.from("expenses")
				.update({ memo: JSON.stringify({ note: crypto.randomUUID() }) })
				.eq("id", expenseId)
				.select("id"),
		]);

		// Then
		expect(
			mutations.map(
				(mutation) => mutation.error !== null || mutation.data?.length === 0,
			),
		).toEqual([true, true]);
	});

	it("denies nonmember and anon public expense delete", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));

		// When
		const mutations = await Promise.all([
			ready.nonmember
				.from("expenses")
				.delete()
				.eq("id", expenseId)
				.select("id"),
			ready.anonymous
				.from("expenses")
				.delete()
				.eq("id", expenseId)
				.select("id"),
		]);

		// Then
		expect(
			mutations.map(
				(mutation) => mutation.error !== null || mutation.data?.length === 0,
			),
		).toEqual([true, true]);
	});
});
