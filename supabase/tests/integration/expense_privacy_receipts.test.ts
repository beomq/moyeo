import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 receipt and OCR row authorization", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("makes an unlinked receipt draft creator-only", async () => {
		// Given
		const ready = fixture.ready();
		const receiptId = crypto.randomUUID();
		const write = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			image_url: crypto.randomUUID(),
			created_by: ready.aId,
		});
		expect(write.error).toBeNull();

		// When
		const reads = await Promise.all([
			ready.a.from("receipts").select("id").eq("id", receiptId),
			ready.b.from("receipts").select("id").eq("id", receiptId),
			ready.c.from("receipts").select("id").eq("id", receiptId),
			ready.nonmember.from("receipts").select("id").eq("id", receiptId),
			ready.anonymous.from("receipts").select("id").eq("id", receiptId),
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

	it("inherits private parent visibility for linked receipt and OCR fields", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const write = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: crypto.randomUUID(),
			ocr_text: crypto.randomUUID(),
			created_by: ready.aId,
		});
		expect(write.error).toBeNull();

		// When
		const reads = await Promise.all([
			ready.a.from("receipts").select("id").eq("id", receiptId),
			ready.b.from("receipts").select("id").eq("id", receiptId),
			ready.c.from("receipts").select("id").eq("id", receiptId),
		]);

		// Then
		expect(reads.map((read) => read.data?.length)).toEqual([1, 0, 0]);
	});

	it("denies a trip owner OCR update of A-private receipt", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const write = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: crypto.randomUUID(),
			created_by: ready.aId,
		});
		expect(write.error).toBeNull();

		// When
		const mutation = await ready.b
			.from("receipts")
			.update({ ocr_text: crypto.randomUUID() })
			.eq("id", receiptId)
			.select("id");

		// Then
		expect(mutation.error).toBeNull();
		expect(mutation.data).toHaveLength(0);
	});

	it("rejects cross-trip receipt linkage", async () => {
		// Given
		const ready = fixture.ready();
		await requireSeed(await seedPrivateExpense(ready, "a"));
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
		const receiptId = crypto.randomUUID();

		// When
		const mutation = await ready.admin.from("receipts").insert({
			id: receiptId,
			trip_id: otherTripId,
			expense_id: ready.webIndividualExpenseId,
			image_url: crypto.randomUUID(),
			created_by: ready.aId,
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});
});
