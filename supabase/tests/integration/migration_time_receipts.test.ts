import { describe, expect, it } from "bun:test";
import {
	EXPECTED_RECEIPT_REVIEW,
	EXPECTED_RECEIPTS,
	inspectReceiptMigration,
	type MigrationReceiptResult,
	seedLegacyReceiptFixture,
} from "./migration_receipt_fixture";
import {
	MigrationScratchDatabase,
	requireTargetMigrationPath,
} from "./migration_scratch_support";

async function migrateReceiptFixture(): Promise<MigrationReceiptResult> {
	const migrationPath = await requireTargetMigrationPath();
	const scratch = await MigrationScratchDatabase.create();
	try {
		await scratch.buildPreTargetBaseline();
		seedLegacyReceiptFixture(scratch);
		scratch.applyMigration(migrationPath);
		return inspectReceiptMigration(scratch);
	} finally {
		await scratch.dispose();
	}
}

describe("Todo 7 migration-time receipt canonicalization", () => {
	it("links only safely eligible expense-side receipt rows", async () => {
		// Given: migrateReceiptFixture builds an authentic pre-target database.
		// When
		const result = await migrateReceiptFixture();

		// Then
		expect(result.receipts).toEqual([...EXPECTED_RECEIPTS]);
	}, 120_000);

	it("records unsafe and conflicting receipt linkage for fail-closed review", async () => {
		// Given: migrateReceiptFixture seeds cross-trip and reciprocal conflicts.
		// When
		const result = await migrateReceiptFixture();

		// Then
		expect(result.review).toEqual([...EXPECTED_RECEIPT_REVIEW]);
	}, 120_000);

	it("grants migrated linked receipt access without exposing unlinked drafts", async () => {
		// Given: migrateReceiptFixture seeds a noncreator accepted member.
		// When
		const result = await migrateReceiptFixture();

		// Then
		expect(result.memberCanReadLinkedReceipt).toBeTrue();
		expect(result.memberCanReadUnlinkedReceipt).toBeFalse();
		expect(result.memberCanReadUnsafeReceipt).toBeFalse();
	}, 120_000);
});
