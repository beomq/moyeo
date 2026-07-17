import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";

const pathAccessSchema = z.object({
	valid: z.boolean(),
	extraSegment: z.boolean(),
	emptyFilename: z.boolean(),
	traversal: z.boolean(),
	lookalike: z.boolean(),
	malformedUuid: z.boolean(),
});

describe("Todo 7 receipt row and object-path security edges", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("denies noncreator private receipt row insertion and deletion", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const creatorReceiptId = crypto.randomUUID();
		const creatorWrite = await ready.a.from("receipts").insert({
			id: creatorReceiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: crypto.randomUUID(),
			created_by: ready.aId,
		});
		expect(creatorWrite.error).toBeNull();

		// When
		const insertion = await ready.b.from("receipts").insert({
			id: crypto.randomUUID(),
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: crypto.randomUUID(),
			created_by: ready.bId,
		});
		const deletion = await ready.b
			.from("receipts")
			.delete()
			.eq("id", creatorReceiptId)
			.select("id");

		// Then
		expect(insertion.error).not.toBeNull();
		expect(deletion.data).toHaveLength(0);
	});

	it("accepts only the exact canonical receipt object path shape", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: crypto.randomUUID(),
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();
		const prefix = `trips/${ready.tripId}/receipts/${receiptId}`;

		// When
		const access = runLocalSql(`
      select set_config('request.jwt.claim.sub', '${ready.aId}', false);
      select jsonb_build_object(
        'valid', private.receipt_object_access('${prefix}/receipt.jpg', true),
        'extraSegment', private.receipt_object_access('${prefix}/nested/receipt.jpg', true),
        'emptyFilename', private.receipt_object_access('${prefix}/', true),
        'traversal', private.receipt_object_access('${prefix}/../receipt.jpg', true),
        'lookalike', private.receipt_object_access(
          'trips/${ready.tripId}/receipt/${receiptId}/receipt.jpg', true
        ),
        'malformedUuid', private.receipt_object_access(
          'trips/not-a-uuid/receipts/${receiptId}/receipt.jpg', true
        )
      );
    `);
		const result = pathAccessSchema.parse(
			JSON.parse(access.output.split("\n").at(-1) ?? "{}"),
		);

		// Then
		expect(access.succeeded).toBeTrue();
		expect(result).toEqual({
			valid: true,
			extraSegment: false,
			emptyFilename: false,
			traversal: false,
			lookalike: false,
			malformedUuid: false,
		});
	});
});
