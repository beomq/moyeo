import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireCanonicalSchema,
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 canonical expense visibility", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("keeps a malformed-memo web individual expense trip-visible", async () => {
		// Given
		const ready = fixture.ready();

		// When
		const reads = await Promise.all([
			ready.a
				.from("expenses")
				.select("id,visibility")
				.eq("id", ready.webIndividualExpenseId),
			ready.b
				.from("expenses")
				.select("id,visibility")
				.eq("id", ready.webIndividualExpenseId),
			ready.c
				.from("expenses")
				.select("id,visibility")
				.eq("id", ready.webIndividualExpenseId),
			ready.nonmember
				.from("expenses")
				.select("id,visibility")
				.eq("id", ready.webIndividualExpenseId),
			ready.anonymous
				.from("expenses")
				.select("id,visibility")
				.eq("id", ready.webIndividualExpenseId),
		]);

		// Then
		expect(reads.map((read) => read.error === null)).toEqual([
			true,
			true,
			true,
			true,
			true,
		]);
		expect(reads.map((read) => read.data?.length)).toEqual([1, 1, 1, 0, 0]);
		expect(reads.slice(0, 3).map((read) => read.data?.[0]?.visibility)).toEqual(
			["trip", "trip", "trip"],
		);
	});

	it("derives creator from auth when an old client omits created_by", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const expenseId = crypto.randomUUID();

		// When
		const mutation = await ready.a
			.from("expenses")
			.insert({
				id: expenseId,
				trip_id: ready.tripId,
				title: crypto.randomUUID(),
				total_amount: 1,
				currency: "KRW",
				fx_rate: 1,
				paid_by: ready.aId,
				split_type: "equal",
				expense_date: "2026-01-01",
				usage_type: "individual",
				memo: "{}",
			})
			.select("created_by,visibility")
			.single();

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data?.created_by === ready.aId).toBeTrue();
		expect(mutation.data?.visibility).toBe("trip");
	});

	it("classifies an explicit old-client mobile marker as creator-private", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const expenseId = crypto.randomUUID();

		// When
		const mutation = await ready.a
			.from("expenses")
			.insert({
				id: expenseId,
				trip_id: ready.tripId,
				title: crypto.randomUUID(),
				total_amount: 1,
				currency: "KRW",
				fx_rate: 1,
				paid_by: ready.aId,
				split_type: "equal",
				expense_date: "2026-01-01",
				usage_type: "private",
				memo: JSON.stringify({
					usageType: "private",
					paymentType: "private",
					isDeposit: false,
				}),
			})
			.select("created_by,visibility")
			.single();

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data?.created_by === ready.aId).toBeTrue();
		expect(mutation.data?.visibility).toBe("private");
	});

	it("shows A-private only to A despite owner and member roles", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const reads = await Promise.all([
			ready.a.from("expenses").select("id").eq("id", expenseId),
			ready.b.from("expenses").select("id").eq("id", expenseId),
			ready.c.from("expenses").select("id").eq("id", expenseId),
			ready.nonmember.from("expenses").select("id").eq("id", expenseId),
			ready.anonymous.from("expenses").select("id").eq("id", expenseId),
		]);

		// Then
		expect(reads.map((read) => read.error === null)).toEqual([
			true,
			true,
			true,
			true,
			true,
		]);
		expect(reads.map((read) => read.data?.length)).toEqual([1, 0, 0, 0, 0]);
	});

	it("shows B-private only to B and not to editor A", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "b"));

		// When
		const reads = await Promise.all([
			ready.a.from("expenses").select("id").eq("id", expenseId),
			ready.b.from("expenses").select("id").eq("id", expenseId),
			ready.c.from("expenses").select("id").eq("id", expenseId),
		]);

		// Then
		expect(reads.map((read) => read.data?.length)).toEqual([0, 1, 0]);
	});

	it("allows the private creator to patch a safe note column", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.a
			.from("expenses")
			.update({
				memo: JSON.stringify({
					note: crypto.randomUUID(),
					usageType: "private",
				}),
			})
			.eq("id", expenseId)
			.select("id");

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data).toHaveLength(1);
	});

	it("denies a trip owner safe-column patch of A-private", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.b
			.from("expenses")
			.update({ memo: JSON.stringify({ note: crypto.randomUUID() }) })
			.eq("id", expenseId)
			.select("id");

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data).toHaveLength(0);
	});

	it("denies a trip owner delete of A-private", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.b
			.from("expenses")
			.delete()
			.eq("id", expenseId)
			.select("id");

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data).toHaveLength(0);
	});

	it("allows the creator to delete A-private", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.a
			.from("expenses")
			.delete()
			.eq("id", expenseId)
			.select("id");

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data).toHaveLength(1);
	});

	it("preserves private visibility when an old client omits visibility", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.a
			.from("expenses")
			.update({ title: crypto.randomUUID() })
			.eq("id", expenseId)
			.select("visibility")
			.single();

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data?.visibility).toBe("private");
	});

	it("preserves private visibility on a malformed legacy memo update", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.a
			.from("expenses")
			.update({ memo: "{" })
			.eq("id", expenseId)
			.select("visibility")
			.single();

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data?.visibility).toBe("private");
	});

	it("exposes canonical schema before evaluating owner override denials", async () => {
		// Given
		const ready = fixture.ready();

		// When
		const probe = requireCanonicalSchema(ready);

		// Then
		await expect(probe).resolves.toBeUndefined();
	});
});
