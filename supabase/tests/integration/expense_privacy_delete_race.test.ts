import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import {
	PrivacyFixture,
	type ReadyPrivacyFixture,
} from "./expense_privacy_fixture";
import {
	type BlockedTransaction,
	ParentRowLock,
	waitForBlockedTransactions,
} from "./local_database_support";

const childCases = [["participant"], ["item"], ["item-member"]] as const;
type ChildKind = (typeof childCases)[number][0];
type DeleteScenario = {
	readonly expenseId: string;
	readonly deleteRow: () => Promise<{ readonly error: unknown | null }>;
	readonly countRows: () => Promise<number | null>;
};

function assertNever(value: never): never {
	throw new TypeError(`Unsupported child kind: ${String(value)}`);
}

async function seedDeleteScenario(
	ready: ReadyPrivacyFixture,
	kind: ChildKind,
): Promise<DeleteScenario> {
	const expenseId = requireSeed(await seedTripExpense(ready, "a"));
	const rowId = crypto.randomUUID();
	switch (kind) {
		case "participant": {
			const write = await ready.a.from("expense_participants").insert({
				id: rowId,
				expense_id: expenseId,
				user_id: ready.aId,
				amount: 1,
			});
			expect(write.error).toBeNull();
			return {
				expenseId,
				deleteRow: async () =>
					ready.a.from("expense_participants").delete().eq("id", rowId),
				countRows: async () =>
					(
						await ready.a
							.from("expense_participants")
							.select("id", { count: "exact", head: true })
							.eq("id", rowId)
					).count,
			};
		}
		case "item": {
			const write = await ready.a.from("expense_items").insert({
				id: rowId,
				expense_id: expenseId,
				name: crypto.randomUUID(),
				amount: 1,
				quantity: 1,
			});
			expect(write.error).toBeNull();
			return {
				expenseId,
				deleteRow: async () =>
					ready.a.from("expense_items").delete().eq("id", rowId),
				countRows: async () =>
					(
						await ready.a
							.from("expense_items")
							.select("id", { count: "exact", head: true })
							.eq("id", rowId)
					).count,
			};
		}
		case "item-member": {
			const itemId = crypto.randomUUID();
			const itemWrite = await ready.a.from("expense_items").insert({
				id: itemId,
				expense_id: expenseId,
				name: crypto.randomUUID(),
				amount: 1,
				quantity: 1,
			});
			expect(itemWrite.error).toBeNull();
			const write = await ready.a.from("expense_item_members").insert({
				id: rowId,
				expense_item_id: itemId,
				user_id: ready.aId,
			});
			expect(write.error).toBeNull();
			return {
				expenseId,
				deleteRow: async () =>
					ready.a.from("expense_item_members").delete().eq("id", rowId),
				countRows: async () =>
					(
						await ready.a
							.from("expense_item_members")
							.select("id", { count: "exact", head: true })
							.eq("id", rowId)
					).count,
			};
		}
		default:
			return assertNever(kind);
	}
}

describe("Todo 7 child deletion and visibility serialization", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it.each(
		childCases,
	)("requires the %s DELETE path to acquire the parent lock", async (kind) => {
		// Given
		const scenario = await seedDeleteScenario(fixture.ready(), kind);
		const parentLock = await ParentRowLock.acquire(scenario.expenseId);

		// When
		const deletionPromise = scenario.deleteRow();
		let blockedTransactions: readonly BlockedTransaction[] = [];
		try {
			blockedTransactions = await waitForBlockedTransactions(
				parentLock.backendPid,
				1,
				20,
			);
		} finally {
			await parentLock.release();
		}
		const deletion = await deletionPromise;

		// Then
		expect(blockedTransactions).toHaveLength(1);
		expect(deletion.error).toBeNull();
		expect(await scenario.countRows()).toBe(0);
	}, 30_000);

	it.each(
		childCases,
	)("serializes %s DELETE against a private transition", async (kind) => {
		// Given
		const ready = fixture.ready();
		const scenario = await seedDeleteScenario(ready, kind);

		// When
		const [transition, deletion] = await Promise.all([
			ready.a.rpc("set_expense_visibility", {
				p_expense_id: scenario.expenseId,
				p_visibility: "private",
			}),
			scenario.deleteRow(),
		]);

		// Then
		expect(deletion.error).toBeNull();
		const parent = await ready.a
			.from("expenses")
			.select("visibility")
			.eq("id", scenario.expenseId)
			.single();
		expect(parent.data?.visibility).toBe(
			transition.error === null ? "private" : "trip",
		);
		expect(await scenario.countRows()).toBe(0);
	}, 30_000);
});
