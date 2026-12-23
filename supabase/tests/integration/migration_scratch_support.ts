import { join } from "node:path";
import { z } from "zod";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import {
	listPreTargetMigrations,
	PLATFORM_SCAFFOLD,
} from "./migration_baseline_support";
import {
	createScratchMarker,
	registerScratchCleanup,
	removeScratchMarker,
	sweepScratchMarkers,
	unregisterScratchCleanup,
} from "./migration_scratch_cleanup";

const TARGET_VERSION = "202607140001";
const COMMAND_TIMEOUT = "30s";
const timeoutCommand = Bun.which("gtimeout") ?? Bun.which("timeout");
const databaseNameSchema = z
	.string()
	.regex(/^expense_privacy_scratch_\d+_[0-9a-f]{32}$/);

type ScratchStage =
	| "timeout_unavailable"
	| "active_baseline"
	| "create_database"
	| "platform_scaffold"
	| "baseline_migration"
	| "seed_fixture"
	| "apply_migration"
	| "inspect_result"
	| "drop_database";

export class MigrationScratchError extends Error {
	override readonly name = "MigrationScratchError";

	constructor(readonly stage: ScratchStage) {
		super(`Todo 7 migration scratch failed at ${stage}`);
	}
}

export class TargetMigrationUnavailableError extends Error {
	override readonly name = "TargetMigrationUnavailableError";

	constructor() {
		super(
			`Todo 7 target migration ${TARGET_VERSION} is absent; deployment-time backfill cannot be proven`,
		);
	}
}

export class MigrationBackfillCompletionMissingError extends Error {
	override readonly name = "MigrationBackfillCompletionMissingError";

	constructor() {
		super(
			`Todo 7 migration ${TARGET_VERSION} did not record deployment-time backfill completion before replay`,
		);
	}
}

function activeDatabaseUrl(): URL {
	const databaseUrl = readLocalSupabaseStatus().databaseUrl;
	if (databaseUrl === null) {
		throw new MigrationScratchError("active_baseline");
	}
	return databaseUrl;
}

function databaseUrl(source: URL, databaseName: string): URL {
	const result = new URL(source);
	result.pathname = `/${databaseNameSchema.parse(databaseName)}`;
	return result;
}

function runCommand(
	command: readonly string[],
	stage: ScratchStage,
	stdin?: Uint8Array,
): Uint8Array {
	if (timeoutCommand === null) {
		throw new MigrationScratchError("timeout_unavailable");
	}
	const result = Bun.spawnSync([timeoutCommand, COMMAND_TIMEOUT, ...command], {
		...(stdin === undefined ? {} : { stdin }),
		stdout: "pipe",
		stderr: "pipe",
	});
	if (result.exitCode !== 0) {
		throw new MigrationScratchError(stage);
	}
	return result.stdout;
}

function runPsql(
	url: URL,
	stage: ScratchStage,
	input: { readonly sql?: string; readonly filePath?: string },
): string {
	const command = [
		"psql",
		url.href,
		"--no-psqlrc",
		"--quiet",
		"--tuples-only",
		"--no-align",
		"--set",
		"ON_ERROR_STOP=1",
		...(input.filePath === undefined ? [] : ["--file", input.filePath]),
	];
	const stdout = runCommand(
		command,
		stage,
		input.sql === undefined ? undefined : new TextEncoder().encode(input.sql),
	);
	return new TextDecoder().decode(stdout).trim();
}

function dropDatabase(sourceUrl: URL, databaseName: string): void {
	runPsql(sourceUrl, "drop_database", {
		sql: `drop database if exists ${databaseNameSchema.parse(databaseName)} with (force);`,
	});
}

export async function requireTargetMigrationPath(): Promise<string> {
	const path = join(
		import.meta.dir,
		"../../migrations/202607140001_expense_privacy.sql",
	);
	if (!(await Bun.file(path).exists())) {
		throw new TargetMigrationUnavailableError();
	}
	return path;
}

export async function sweepScratchDatabases(): Promise<number> {
	const source = activeDatabaseUrl();
	return sweepScratchMarkers((databaseName) => {
		dropDatabase(source, databaseName);
	});
}

export class MigrationScratchDatabase {
	private disposed = false;

	private constructor(
		private readonly sourceUrl: URL,
		private readonly scratchUrl: URL,
		private readonly markerPath: string,
	) {}

	static async create(): Promise<MigrationScratchDatabase> {
		await sweepScratchDatabases();
		const sourceUrl = activeDatabaseUrl();
		const databaseName = databaseNameSchema.parse(
			`expense_privacy_scratch_${process.pid}_${crypto.randomUUID().replaceAll("-", "")}`,
		);
		const markerPath = await createScratchMarker(databaseName);
		registerScratchCleanup(databaseName, markerPath, () => {
			dropDatabase(sourceUrl, databaseName);
		});
		try {
			runPsql(sourceUrl, "create_database", {
				sql: `create database ${databaseName} template template0;`,
			});
		} catch (error) {
			unregisterScratchCleanup(databaseName);
			await removeScratchMarker(markerPath);
			throw error;
		}
		return new MigrationScratchDatabase(
			sourceUrl,
			databaseUrl(sourceUrl, databaseName),
			markerPath,
		);
	}

	async buildPreTargetBaseline(): Promise<void> {
		runPsql(this.scratchUrl, "platform_scaffold", { sql: PLATFORM_SCAFFOLD });
		const migrationDirectory = join(import.meta.dir, "../../migrations");
		const migrations = await listPreTargetMigrations(
			migrationDirectory,
			TARGET_VERSION,
		);
		if (migrations.length === 0) {
			throw new MigrationScratchError("baseline_migration");
		}
		for (const migrationPath of migrations) {
			const version = migrationPath.split("/").at(-1)?.slice(0, 12);
			if (version === undefined) {
				throw new MigrationScratchError("baseline_migration");
			}
			runPsql(this.scratchUrl, "baseline_migration", {
				filePath: migrationPath,
			});
			runPsql(this.scratchUrl, "baseline_migration", {
				sql: `insert into supabase_migrations.schema_migrations (version)
				values ('${version}') on conflict do nothing;`,
			});
		}
	}

	executeFixture(sql: string): void {
		runPsql(this.scratchUrl, "seed_fixture", { sql });
	}

	applyMigration(filePath: string): void {
		runPsql(this.scratchUrl, "apply_migration", { filePath });
	}

	inspect(sql: string): string {
		return runPsql(this.scratchUrl, "inspect_result", { sql });
	}

	requireMigrationCompletion(): void {
		const catalogExists = this.inspect(
			"select to_regclass('private.expense_privacy_backfill_runs') is not null;",
		);
		if (catalogExists !== "t") {
			throw new MigrationBackfillCompletionMissingError();
		}
		const completionExists = this.inspect(`
			select count(*) = 1
			from private.expense_privacy_backfill_runs
			where migration_version = '${TARGET_VERSION}' and completed_at is not null;
		`);
		if (completionExists !== "t") {
			throw new MigrationBackfillCompletionMissingError();
		}
	}

	async dispose(): Promise<void> {
		if (this.disposed) {
			return;
		}
		this.disposed = true;
		const databaseName = databaseNameSchema.parse(
			this.scratchUrl.pathname.slice(1),
		);
		dropDatabase(this.sourceUrl, databaseName);
		unregisterScratchCleanup(databaseName);
		await removeScratchMarker(this.markerPath);
	}
}
