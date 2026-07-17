import { describe, expect, it } from "bun:test";
import { join } from "node:path";
import {
	MigrationScratchDatabase,
	requireTargetMigrationPath,
} from "./migration_scratch_support";

class AtomicFollowUpMigrationUnavailableError extends Error {
	override readonly name = "AtomicFollowUpMigrationUnavailableError";

	constructor() {
		super("Todo 11 atomic follow-up migration is absent");
	}
}

async function requireAtomicFollowUpMigrationPath(): Promise<string> {
	const path = join(
		import.meta.dir,
		"../../migrations/202607160001_expense_create_atomicity.sql",
	);
	if (!(await Bun.file(path).exists())) {
		throw new AtomicFollowUpMigrationUnavailableError();
	}
	return path;
}

describe("Todo 11 append-only atomic create migration", () => {
	it("applies after the confirmed 001 privacy migration in a fresh scratch chain", async () => {
		// Given
		const targetMigration = await requireTargetMigrationPath();
		const followUpMigration = await requireAtomicFollowUpMigrationPath();
		const scratch = await MigrationScratchDatabase.create();
		try {
			await scratch.buildPreTargetBaseline();

			// When
			scratch.applyMigration(targetMigration);
			scratch.applyMigration(followUpMigration);
			const result = scratch.inspect(`
				select count(*) = 1
				from pg_catalog.pg_proc function
				where function.oid = to_regprocedure(
					'public.create_expense_with_participants(uuid,uuid,text,numeric,text,numeric,uuid,date,text,text,jsonb)'
				)
					and not function.prosecdef;
			`);

			// Then
			expect(result).toBe("t");
		} finally {
			await scratch.dispose();
		}
	}, 120_000);
});
