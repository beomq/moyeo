import { describe, expect, it } from "bun:test";
import {
	EXPECTED_AUDIT,
	EXPECTED_EXPENSES,
	EXPECTED_REDACTED_COLUMNS,
	EXPECTED_REVIEW,
	inspectMigrationBackfill,
	seedLegacyBackfillFixture,
} from "./migration_backfill_fixture";
import {
	MigrationScratchDatabase,
	requireTargetMigrationPath,
} from "./migration_scratch_support";

describe("Todo 7 migration-time expense privacy backfill", () => {
	it("backfills the pre-migration fixture without a test replay call", async () => {
		// Given
		const migrationPath = await requireTargetMigrationPath();
		const scratch = await MigrationScratchDatabase.create();
		try {
			await scratch.buildPreTargetBaseline();
			seedLegacyBackfillFixture(scratch);

			// When
			scratch.applyMigration(migrationPath);
			scratch.requireMigrationCompletion();
			const result = inspectMigrationBackfill(scratch);

			// Then
			expect(result.migrationCompleted).toBeTrue();
			expect(result.expenses).toEqual([...EXPECTED_EXPENSES]);
			expect(result.auditColumns).toEqual([...EXPECTED_REDACTED_COLUMNS]);
			expect(result.audit).toEqual([...EXPECTED_AUDIT]);
			expect(result.reviewColumns).toEqual([...EXPECTED_REDACTED_COLUMNS]);
			expect(result.review).toEqual([...EXPECTED_REVIEW]);
		} finally {
			await scratch.dispose();
		}
	}, 120_000);
});
