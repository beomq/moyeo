import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedPrivateExpense,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { seedBypassPrivateChildren } from "./local_database_support";

describe("Todo 7 expense child authorization", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("shows an existing legacy private participant only to the creator", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const children = seedBypassPrivateChildren(ready, expenseId);

		// When
		const reads = await Promise.all([
			ready.a
				.from("expense_participants")
				.select("id")
				.eq("id", children.participantId),
			ready.b
				.from("expense_participants")
				.select("id")
				.eq("id", children.participantId),
			ready.c
				.from("expense_participants")
				.select("id")
				.eq("id", children.participantId),
		]);

		// Then
		expect(reads.map((read) => read.error === null)).toEqual([
			true,
			true,
			true,
		]);
		expect(reads.map((read) => read.data?.length)).toEqual([1, 0, 0]);
	});

	it("shows existing legacy private item rows only to the creator", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const children = seedBypassPrivateChildren(ready, expenseId);

		// When
		const reads = await Promise.all([
			ready.a.from("expense_items").select("id").eq("id", children.itemId),
			ready.b.from("expense_items").select("id").eq("id", children.itemId),
			ready.c.from("expense_items").select("id").eq("id", children.itemId),
			ready.a
				.from("expense_item_members")
				.select("id")
				.eq("id", children.itemMemberId),
			ready.b
				.from("expense_item_members")
				.select("id")
				.eq("id", children.itemMemberId),
		]);

		// Then
		expect(reads.map((read) => read.data?.length)).toEqual([1, 0, 0, 1, 0]);
	});

	it("denies trip-owner participant insertion beneath A-private", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.b.from("expense_participants").insert({
			expense_id: expenseId,
			user_id: ready.bId,
			amount: 1,
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("denies participant reparenting between trip-visible expenses", async () => {
		// Given
		const ready = fixture.ready();
		const sourceId = requireSeed(await seedTripExpense(ready, "a"));
		const targetId = requireSeed(await seedTripExpense(ready, "a"));
		const childId = crypto.randomUUID();
		const childWrite = await ready.a.from("expense_participants").insert({
			id: childId,
			expense_id: sourceId,
			user_id: ready.aId,
			amount: 1,
		});
		expect(childWrite.error).toBeNull();

		// When
		const mutation = await ready.a
			.from("expense_participants")
			.update({ expense_id: targetId })
			.eq("id", childId);

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("denies item reparenting between trip-visible expenses", async () => {
		// Given
		const ready = fixture.ready();
		const sourceId = requireSeed(await seedTripExpense(ready, "a"));
		const targetId = requireSeed(await seedTripExpense(ready, "a"));
		const itemId = crypto.randomUUID();
		const itemWrite = await ready.a.from("expense_items").insert({
			id: itemId,
			expense_id: sourceId,
			name: crypto.randomUUID(),
			amount: 1,
			quantity: 1,
		});
		expect(itemWrite.error).toBeNull();

		// When
		const mutation = await ready.a
			.from("expense_items")
			.update({ expense_id: targetId })
			.eq("id", itemId);

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("denies item-member reparenting between items", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));
		const sourceItemId = crypto.randomUUID();
		const targetItemId = crypto.randomUUID();
		const itemWrite = await ready.a.from("expense_items").insert([
			{
				id: sourceItemId,
				expense_id: expenseId,
				name: crypto.randomUUID(),
				amount: 1,
				quantity: 1,
			},
			{
				id: targetItemId,
				expense_id: expenseId,
				name: crypto.randomUUID(),
				amount: 1,
				quantity: 1,
			},
		]);
		expect(itemWrite.error).toBeNull();
		const memberId = crypto.randomUUID();
		const memberWrite = await ready.a.from("expense_item_members").insert({
			id: memberId,
			expense_item_id: sourceItemId,
			user_id: ready.aId,
		});
		expect(memberWrite.error).toBeNull();

		// When
		const mutation = await ready.a
			.from("expense_item_members")
			.update({ expense_item_id: targetItemId })
			.eq("id", memberId);

		// Then
		expect(mutation.error).not.toBeNull();
	});
});
