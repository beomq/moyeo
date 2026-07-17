import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import {
	ParentRowLock,
	waitForBlockedTransactions,
} from "./local_database_support";

describe("Todo 7 visibility and child-write serialization", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("serializes public-to-private against participant insertion to one valid outcome", async () => {
		// Given
		const ready = fixture.ready();
		const probeId = requireSeed(await seedTripExpense(ready, "a"));
		const rpcProbe = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: probeId,
			p_visibility: "trip",
		});
		expect(rpcProbe.error).toBeNull();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));
		const parentLock = await ParentRowLock.acquire(expenseId);

		// When
		const transitionPromise = Promise.resolve(
			ready.a.rpc("set_expense_visibility", {
				p_expense_id: expenseId,
				p_visibility: "private",
			}),
		);
		const childWritePromise = Promise.resolve(
			ready.a.from("expense_participants").insert({
				expense_id: expenseId,
				user_id: ready.aId,
				amount: 1,
			}),
		);
		const blockedTransactions = await waitForBlockedTransactions(
			parentLock.backendPid,
			2,
		);
		await parentLock.release();
		const [transition, childWrite] = await Promise.all([
			transitionPromise,
			childWritePromise,
		]);

		// Then
		expect(blockedTransactions).toHaveLength(2);
		expect(
			new Set(blockedTransactions.map((blocked) => blocked.backendPid)).size,
		).toBe(2);
		expect(
			new Set(blockedTransactions.map((blocked) => blocked.transactionId)).size,
		).toBe(1);
		const transitionSucceeded = transition.error === null;
		const childSucceeded = childWrite.error === null;
		expect(Number(transitionSucceeded) + Number(childSucceeded)).toBe(1);
		const parent = await ready.a
			.from("expenses")
			.select("visibility")
			.eq("id", expenseId)
			.single();
		const children = await ready.a
			.from("expense_participants")
			.select("id", { count: "exact", head: true })
			.eq("expense_id", expenseId);
		expect(parent.error).toBeNull();
		expect(children.error).toBeNull();
		expect(
			parent.data?.visibility === "private"
				? children.count
				: parent.data?.visibility,
		).toBe(transitionSucceeded ? 0 : "trip");
		expect(children.count).toBe(childSucceeded ? 1 : 0);
	});

	it("completes repeated visibility-transition races without a deadlock", async () => {
		// Given
		const ready = fixture.ready();
		const expenseIds = await Promise.all(
			Array.from({ length: 10 }, async () =>
				requireSeed(await seedTripExpense(ready, "a")),
			),
		);

		// When
		const outcomes = await Promise.all(
			expenseIds.map(async (expenseId) => {
				const mutations = await Promise.all([
					ready.a.rpc("set_expense_visibility", {
						p_expense_id: expenseId,
						p_visibility: "private",
					}),
					ready.a.rpc("set_expense_visibility", {
						p_expense_id: expenseId,
						p_visibility: "trip",
					}),
				]);
				const parent = await ready.a
					.from("expenses")
					.select("visibility")
					.eq("id", expenseId)
					.single();
				return { mutations, parent };
			}),
		);

		// Then
		expect(
			outcomes
				.flatMap((outcome) => outcome.mutations)
				.every((mutation) => mutation.error === null),
		).toBeTrue();
		expect(
			outcomes.every((outcome) =>
				["trip", "private"].includes(outcome.parent.data?.visibility ?? ""),
			),
		).toBeTrue();
	});
});
