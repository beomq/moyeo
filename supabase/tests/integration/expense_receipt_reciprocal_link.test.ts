import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import {
	PrivacyFixture,
	type ReadyPrivacyFixture,
} from "./expense_privacy_fixture";

const failureCases = [
	["already-linked"],
	["cross-trip"],
	["creator-conflict"],
] as const;
type FailureKind = (typeof failureCases)[number][0];
type BlockedDraft = {
	readonly receiptId: string;
	readonly expenseId: string | null;
	readonly tripId: string;
	readonly creatorId: string;
};

function privateExpenseRow(
	ready: ReadyPrivacyFixture,
	expenseId: string,
	receiptId: string,
) {
	return {
		id: expenseId,
		trip_id: ready.tripId,
		title: crypto.randomUUID(),
		total_amount: 1,
		currency: "KRW",
		fx_rate: 1,
		paid_by: ready.aId,
		split_type: "equal",
		expense_date: "2026-01-01",
		created_by: ready.aId,
		usage_type: "private",
		visibility: "private",
		receipt_id: receiptId,
		memo: JSON.stringify({
			payerType: "individual",
			usageType: "private",
			paymentType: "private",
			isDeposit: false,
			isRequest: false,
		}),
	};
}

async function seedBlockedDraft(
	fixture: PrivacyFixture,
	ready: ReadyPrivacyFixture,
	kind: FailureKind,
): Promise<BlockedDraft> {
	const receiptId = crypto.randomUUID();
	switch (kind) {
		case "already-linked": {
			const linkedExpenseId = requireSeed(await seedPrivateExpense(ready, "a"));
			const write = await ready.a.from("receipts").insert({
				id: receiptId,
				trip_id: ready.tripId,
				expense_id: linkedExpenseId,
				image_url: `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`,
				created_by: ready.aId,
			});
			expect(write.error).toBeNull();
			return {
				receiptId,
				expenseId: linkedExpenseId,
				tripId: ready.tripId,
				creatorId: ready.aId,
			};
		}
		case "cross-trip": {
			const otherTripId = crypto.randomUUID();
			await fixture.trackExtraTrip(otherTripId);
			const tripWrite = await ready.admin.from("trips").insert({
				id: otherTripId,
				title: crypto.randomUUID(),
				start_date: "2026-01-01",
				end_date: "2026-01-02",
				base_currency: "KRW",
				created_by: ready.bId,
			});
			expect(tripWrite.error).toBeNull();
			const write = await ready.admin.from("receipts").insert({
				id: receiptId,
				trip_id: otherTripId,
				image_url: `trips/${otherTripId}/receipts/${receiptId}/receipt.jpg`,
				created_by: ready.aId,
			});
			expect(write.error).toBeNull();
			return {
				receiptId,
				expenseId: null,
				tripId: otherTripId,
				creatorId: ready.aId,
			};
		}
		case "creator-conflict": {
			const write = await ready.admin.from("receipts").insert({
				id: receiptId,
				trip_id: ready.tripId,
				image_url: `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`,
				created_by: ready.bId,
			});
			expect(write.error).toBeNull();
			return {
				receiptId,
				expenseId: null,
				tripId: ready.tripId,
				creatorId: ready.bId,
			};
		}
		default: {
			const impossible: never = kind;
			throw new TypeError(
				`Unsupported reciprocal failure: ${String(impossible)}`,
			);
		}
	}
}

describe("Todo 7 reciprocal draft receipt linkage", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("atomically links a creator draft when its private expense is created", async () => {
		// Given
		const ready = fixture.ready();
		const receiptId = crypto.randomUUID();
		const expenseId = crypto.randomUUID();
		const draftWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			image_url: `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`,
			created_by: ready.aId,
		});
		expect(draftWrite.error).toBeNull();

		// When
		const expenseWrite = await ready.a
			.from("expenses")
			.insert(privateExpenseRow(ready, expenseId, receiptId))
			.select("id,visibility,receipt_id")
			.single();
		const [canonicalReceipt, creatorRead, ownerRead, memberRead] =
			await Promise.all([
				ready.admin
					.from("receipts")
					.select("id,expense_id,trip_id,created_by")
					.eq("id", receiptId)
					.single(),
				ready.a.from("receipts").select("id").eq("id", receiptId),
				ready.b.from("receipts").select("id").eq("id", receiptId),
				ready.c.from("receipts").select("id").eq("id", receiptId),
			]);
		const repair = await ready.a
			.from("receipts")
			.update({ expense_id: expenseId })
			.eq("id", receiptId)
			.select("id");

		// Then
		expect(expenseWrite.error).toBeNull();
		expect(expenseWrite.data).toEqual({
			id: expenseId,
			visibility: "private",
			receipt_id: receiptId,
		});
		expect(canonicalReceipt.data).toEqual({
			id: receiptId,
			expense_id: expenseId,
			trip_id: ready.tripId,
			created_by: ready.aId,
		});
		expect(creatorRead.data).toHaveLength(1);
		expect(ownerRead.data).toHaveLength(0);
		expect(memberRead.data).toHaveLength(0);
		expect(repair.error).not.toBeNull();
	});

	it.each(
		failureCases,
	)("rolls back private creation for a %s receipt", async (kind) => {
		// Given
		const ready = fixture.ready();
		const draft = await seedBlockedDraft(fixture, ready, kind);
		const expenseId = crypto.randomUUID();

		// When
		const mutation = await ready.a
			.from("expenses")
			.insert(privateExpenseRow(ready, expenseId, draft.receiptId))
			.select("id,visibility,receipt_id");
		const [expenseRows, receipt] = await Promise.all([
			ready.admin.from("expenses").select("id").eq("id", expenseId),
			ready.admin
				.from("receipts")
				.select("id,expense_id,trip_id,created_by")
				.eq("id", draft.receiptId)
				.single(),
		]);

		// Then
		expect(mutation.error).not.toBeNull();
		expect(expenseRows.data).toHaveLength(0);
		expect(receipt.data).toEqual({
			id: draft.receiptId,
			expense_id: draft.expenseId,
			trip_id: draft.tripId,
			created_by: draft.creatorId,
		});
	});
});
