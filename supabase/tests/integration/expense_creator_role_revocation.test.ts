import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedPrivateExpense,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 creator authorization after role revocation", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it.each([
		["patch"],
		["delete"],
		["receipt-insert"],
		["receipt-delete"],
		["visibility"],
	] as const)("denies viewer creator %s", async (operation) => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedTripExpense(ready, "a"));
		const existingReceiptId = crypto.randomUUID();
		if (operation === "receipt-delete") {
			const receiptWrite = await ready.a.from("receipts").insert({
				id: existingReceiptId,
				trip_id: ready.tripId,
				expense_id: expenseId,
				image_url: crypto.randomUUID(),
				created_by: ready.aId,
			});
			expect(receiptWrite.error).toBeNull();
		}
		const demotion = await ready.admin
			.from("trip_members")
			.update({ role: "viewer" })
			.eq("trip_id", ready.tripId)
			.eq("user_id", ready.aId);
		expect(demotion.error).toBeNull();

		// When
		let denied: boolean;
		switch (operation) {
			case "patch": {
				const mutation = await ready.a
					.from("expenses")
					.update({ title: crypto.randomUUID() })
					.eq("id", expenseId)
					.select("id");
				denied = mutation.data?.length === 0;
				break;
			}
			case "delete": {
				const mutation = await ready.a
					.from("expenses")
					.delete()
					.eq("id", expenseId)
					.select("id");
				denied = mutation.data?.length === 0;
				break;
			}
			case "receipt-insert": {
				const mutation = await ready.a.from("receipts").insert({
					id: crypto.randomUUID(),
					trip_id: ready.tripId,
					expense_id: expenseId,
					image_url: crypto.randomUUID(),
					created_by: ready.aId,
				});
				denied = mutation.error !== null;
				break;
			}
			case "receipt-delete": {
				const mutation = await ready.a
					.from("receipts")
					.delete()
					.eq("id", existingReceiptId)
					.select("id");
				denied = mutation.data?.length === 0;
				break;
			}
			case "visibility": {
				const mutation = await ready.a.rpc("set_expense_visibility", {
					p_expense_id: expenseId,
					p_visibility: "private",
				});
				denied = mutation.error !== null;
				break;
			}
			default: {
				const impossible: never = operation;
				throw new TypeError(
					`Unsupported revoked operation: ${String(impossible)}`,
				);
			}
		}
		await ready.admin
			.from("trip_members")
			.update({ role: "editor" })
			.eq("trip_id", ready.tripId)
			.eq("user_id", ready.aId);

		// Then
		expect(denied).toBeTrue();
	});

	it("returns the same denial shape for forbidden and absent visibility targets", async () => {
		// Given
		const ready = fixture.ready();
		const hiddenExpenseId = requireSeed(await seedPrivateExpense(ready, "b"));

		// When
		const [forbidden, absent] = await Promise.all([
			ready.a.rpc("set_expense_visibility", {
				p_expense_id: hiddenExpenseId,
				p_visibility: "private",
			}),
			ready.a.rpc("set_expense_visibility", {
				p_expense_id: crypto.randomUUID(),
				p_visibility: "private",
			}),
		]);
		// Then
		expect(forbidden.error).not.toBeNull();
		expect(absent.error).not.toBeNull();
		expect(forbidden.error?.code).toBe(absent.error?.code);
		expect(forbidden.error?.message).toBe(absent.error?.message);
	});
});
