import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	ContractUnavailableError,
	requireSeed,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import type { ReadyPrivacyFixture } from "./expense_privacy_fixture";
import { PrivacyFixture } from "./expense_privacy_fixture";

type PublicChildren = {
	readonly expenseId: string;
	readonly participantId: string;
	readonly itemId: string;
	readonly itemMemberId: string;
};

async function seedPublicChildren(
	ready: ReadyPrivacyFixture,
): Promise<PublicChildren> {
	const expenseId = requireSeed(await seedTripExpense(ready, "a"));
	const participantId = crypto.randomUUID();
	const itemId = crypto.randomUUID();
	const itemMemberId = crypto.randomUUID();
	const writes = await Promise.all([
		ready.a.from("expense_participants").insert({
			id: participantId,
			expense_id: expenseId,
			user_id: ready.aId,
			amount: 1,
		}),
		ready.a.from("expense_items").insert({
			id: itemId,
			expense_id: expenseId,
			name: crypto.randomUUID(),
			amount: 1,
			quantity: 1,
		}),
	]);
	if (writes.some((write) => write.error !== null)) {
		throw new ContractUnavailableError("public_child_fixture");
	}
	const memberWrite = await ready.a.from("expense_item_members").insert({
		id: itemMemberId,
		expense_item_id: itemId,
		user_id: ready.aId,
	});
	if (memberWrite.error !== null) {
		throw new ContractUnavailableError("public_item_member_fixture");
	}
	return { expenseId, participantId, itemId, itemMemberId };
}

describe("Todo 7 public child nonmember write denial", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("denies nonmember and anon child insert", async () => {
		// Given
		const ready = fixture.ready();
		const children = await seedPublicChildren(ready);

		// When
		const mutations = await Promise.all([
			ready.nonmember.from("expense_participants").insert({
				expense_id: children.expenseId,
				user_id: ready.nonmemberId,
				amount: 1,
			}),
			ready.nonmember.from("expense_items").insert({
				expense_id: children.expenseId,
				name: crypto.randomUUID(),
				amount: 1,
				quantity: 1,
			}),
			ready.nonmember.from("expense_item_members").insert({
				expense_item_id: children.itemId,
				user_id: ready.nonmemberId,
			}),
			ready.anonymous.from("expense_participants").insert({
				expense_id: children.expenseId,
				user_id: ready.nonmemberId,
				amount: 1,
			}),
			ready.anonymous.from("expense_items").insert({
				expense_id: children.expenseId,
				name: crypto.randomUUID(),
				amount: 1,
				quantity: 1,
			}),
			ready.anonymous.from("expense_item_members").insert({
				expense_item_id: children.itemId,
				user_id: ready.nonmemberId,
			}),
		]);

		// Then
		expect(mutations.every((mutation) => mutation.error !== null)).toBeTrue();
	});

	it("denies nonmember and anon child update", async () => {
		// Given
		const ready = fixture.ready();
		const children = await seedPublicChildren(ready);

		// When
		const mutations = await Promise.all([
			ready.nonmember
				.from("expense_participants")
				.update({ amount: 2 })
				.eq("id", children.participantId)
				.select("id"),
			ready.nonmember
				.from("expense_items")
				.update({ amount: 2 })
				.eq("id", children.itemId)
				.select("id"),
			ready.nonmember
				.from("expense_item_members")
				.update({ user_id: ready.nonmemberId })
				.eq("id", children.itemMemberId)
				.select("id"),
			ready.anonymous
				.from("expense_participants")
				.update({ amount: 2 })
				.eq("id", children.participantId)
				.select("id"),
			ready.anonymous
				.from("expense_items")
				.update({ amount: 2 })
				.eq("id", children.itemId)
				.select("id"),
			ready.anonymous
				.from("expense_item_members")
				.update({ user_id: ready.nonmemberId })
				.eq("id", children.itemMemberId)
				.select("id"),
		]);

		// Then
		expect(
			mutations.every(
				(mutation) => mutation.error !== null || mutation.data?.length === 0,
			),
		).toBeTrue();
	});

	it("denies nonmember and anon child delete", async () => {
		// Given
		const ready = fixture.ready();
		const children = await seedPublicChildren(ready);

		// When
		const mutations = await Promise.all([
			ready.nonmember
				.from("expense_participants")
				.delete()
				.eq("id", children.participantId)
				.select("id"),
			ready.nonmember
				.from("expense_items")
				.delete()
				.eq("id", children.itemId)
				.select("id"),
			ready.nonmember
				.from("expense_item_members")
				.delete()
				.eq("id", children.itemMemberId)
				.select("id"),
			ready.anonymous
				.from("expense_participants")
				.delete()
				.eq("id", children.participantId)
				.select("id"),
			ready.anonymous
				.from("expense_items")
				.delete()
				.eq("id", children.itemId)
				.select("id"),
			ready.anonymous
				.from("expense_item_members")
				.delete()
				.eq("id", children.itemMemberId)
				.select("id"),
		]);

		// Then
		expect(
			mutations.every(
				(mutation) => mutation.error !== null || mutation.data?.length === 0,
			),
		).toBeTrue();
	});
});
