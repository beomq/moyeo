import { afterEach, describe, expect, it } from "bun:test";
import { readFileSync, statSync } from "node:fs";
import { mkdir, readFile, stat } from "node:fs/promises";
import { join } from "node:path";
import {
	EXPECTED_PRODUCTION_PROJECT_REF,
	parseImportOptions,
	runDatabasePhases,
	type CommandExecutor,
} from "../../scripts/curated_catalog_import_runtime";

const productionPassword = "production-secret-not-for-argv";
const productionUrl = `postgresql://postgres.${EXPECTED_PRODUCTION_PROJECT_REF}:${productionPassword}@aws-1-ap-northeast-1.pooler.supabase.com:5432/postgres?sslmode=verify-full`;
const expectedBackupTables = [
	"country_catalog", "city_catalog", "city_aliases", "catalog_versions",
	"curated_country_catalog", "curated_destination_catalog",
] as const;
const validArchiveListing = expectedBackupTables.map((table, index) =>
	`${4100 + index}; 0 ${18000 + index} TABLE DATA public ${table} postgres`
).join("\n");
const temporaryDirectories: string[] = [];

async function temporaryDirectory(): Promise<string> {
	const path = Bun.fileURLToPath(new URL(`file://${process.env.TMPDIR ?? "/tmp"}/curated-runtime-${crypto.randomUUID()}`));
	await mkdir(path, { recursive: true });
	temporaryDirectories.push(path);
	return path;
}

afterEach(async () => {
	for (const path of temporaryDirectories.splice(0)) await Bun.$`rm -rf ${path}`.quiet();
});

function successfulExecutor(calls: string[], passfiles: string[]): CommandExecutor {
	return (command, _stdin, environment = {}) => {
		calls.push(command.join(" "));
		expect(command.join(" ")).not.toContain(productionPassword);
		if (environment.PGPASSFILE) {
			passfiles.push(environment.PGPASSFILE);
			expect(statSync(environment.PGPASSFILE).mode & 0o777).toBe(0o600);
			expect(readFileSync(environment.PGPASSFILE, "utf8")).toContain(productionPassword);
		}
		if (command[1] === "--version") return { stdout: `${command[0]} (PostgreSQL) 17.6\n`, stderr: "" };
		if (command[0] === "pg_dump") return { stdout: "archive-bytes", stderr: "" };
		if (command[0] === "pg_restore") return { stdout: validArchiveListing, stderr: "" };
		return { stdout: "", stderr: "" };
	};
}

describe("curated catalog production runtime", () => {
	it("rejects ambiguous or incomplete production selection before a connection is possible", () => {
		expect(() => parseImportOptions(["--local-only", "--production"], {})).toThrow("import_mode_invalid");
		expect(() => parseImportOptions(["--production"], {})).toThrow("production_confirmation_required");
		expect(() => parseImportOptions([
			"--production", "--project-ref", EXPECTED_PRODUCTION_PROJECT_REF,
			"--confirm-project-ref", "another-project",
		], { CURATED_CATALOG_PRODUCTION_DB_URL: productionUrl })).toThrow("production_confirmation_required");
	});

	it("accepts only the exact reviewed Supabase endpoint with verify-full TLS", () => {
		const args = [
			"--production", "--project-ref", EXPECTED_PRODUCTION_PROJECT_REF,
			"--confirm-project-ref", EXPECTED_PRODUCTION_PROJECT_REF,
		];
		expect(() => parseImportOptions(args, {})).toThrow("production_database_url_missing");
		for (const rejected of [
			productionUrl.replace("sslmode=verify-full", "sslmode=require"),
			`${productionUrl}&sslmode=disable`,
			productionUrl.replace("aws-1-ap-northeast-1.pooler.supabase.com", "attacker.example"),
			productionUrl.replace("aws-1-ap-northeast-1.pooler.supabase.com", `${EXPECTED_PRODUCTION_PROJECT_REF}.attacker.example`),
			productionUrl.replace("postgres.cxtswiucbejfbiycotss", "postgres.unrelated"),
		]) expect(() => parseImportOptions(args, { CURATED_CATALOG_PRODUCTION_DB_URL: rejected })).toThrow();
		expect(parseImportOptions(args, { CURATED_CATALOG_PRODUCTION_DB_URL: productionUrl })).toMatchObject({ mode: "production", dryRun: false });
		const directUrl = `postgresql://postgres:${productionPassword}@db.${EXPECTED_PRODUCTION_PROJECT_REF}.supabase.co:5432/postgres?sslmode=verify-full`;
		expect(parseImportOptions(args, { CURATED_CATALOG_PRODUCTION_DB_URL: directUrl }).mode).toBe("production");
	});

	it("preserves explicit local-only mode and isolates its URL", () => {
		expect(parseImportOptions(["--local-only", "--dry-run"], {
			CURATED_CATALOG_DB_URL: "postgresql://postgres:postgres@127.0.0.1:60000/postgres",
		})).toMatchObject({ mode: "local", dryRun: true });
		expect(() => parseImportOptions(["--local-only", "--project-ref", EXPECTED_PRODUCTION_PROJECT_REF], {
			CURATED_CATALOG_DB_URL: "postgresql://postgres:postgres@127.0.0.1:60000/postgres",
		})).toThrow("arguments_invalid");
	});

	it("enables native local import only for the experimental flag and a strict loopback URL", () => {
		const url = "postgresql://postgres:postgres@127.0.0.1:54322/postgres";
		const native = { SUPABASE_EXPERIMENTAL_STACK_ENABLED: "1" };
		expect(parseImportOptions(["--local-only"], { CURATED_CATALOG_DB_URL: url })).not.toHaveProperty("nativeLocal");
		expect(parseImportOptions(["--local-only"], { CURATED_CATALOG_DB_URL: url, SUPABASE_EXPERIMENTAL_STACK_ENABLED: "true" })).not.toHaveProperty("nativeLocal");
		expect(parseImportOptions(["--local-only"], { CURATED_CATALOG_DB_URL: url, ...native })).toMatchObject({ mode: "local", nativeLocal: true });
		for (const rejected of [
			url.replace("127.0.0.1", "db.example.com"),
			url.replace("127.0.0.1", "127.0.0.1.attacker.example"),
			`${url}?host=db.example.com`,
			`${url}?sslmode=require`,
			url.replace(":54322", ""),
			url.replace(":54322/postgres", ":54322/other"),
			url.replace("postgresql:", "mysql:"),
		]) expect(() => parseImportOptions(["--local-only"], { CURATED_CATALOG_DB_URL: rejected, ...native })).toThrow();
	});

	it("runs native local backup with direct PostgreSQL clients and never invokes docker", async () => {
		const directory = await temporaryDirectory();
		const backupPath = join(directory, "native.dump");
		const calls: string[] = [], environments: Record<string, string | undefined>[] = [];
		const execute: CommandExecutor = (command, _stdin, environment = {}) => {
			calls.push(command.join(" "));
			environments.push({ ...environment });
			if (command[0] === "pg_dump") return { stdout: "archive-bytes", stderr: "" };
			if (command[0] === "pg_restore") return { stdout: validArchiveListing, stderr: "" };
			return { stdout: "", stderr: "" };
		};
		await runDatabasePhases({
			dbUrl: "postgresql://postgres:postgres@127.0.0.1:54322/postgres", mode: "local", nativeLocal: true, dryRun: false,
			backupPath, execute, preflightSql: "preflight", importSql: "import", verificationSql: "verify",
		});
		expect(calls.map((call) => call.split(" ", 1)[0])).toEqual(["psql", "pg_dump", "pg_restore", "psql", "psql"]);
		expect(calls.join(" ")).not.toContain("docker");
		expect(calls[1]).toContain(expectedBackupTables.map((table) => `--table=public.${table}`).join(" "));
		expect(calls[2]).toBe(`pg_restore --list ${backupPath}`);
		expect(environments[1]).toMatchObject({ PGHOST: "127.0.0.1", PGPORT: "54322", PGDATABASE: "postgres", PGUSER: "postgres", PGSSLMODE: "disable" });
		expect(await Bun.file(backupPath).text()).toBe("archive-bytes");
		expect((await stat(backupPath)).mode & 0o777).toBe(0o600);
	});

	it("rejects an invalid native local archive before import", async () => {
		const directory = await temporaryDirectory();
		const calls: string[] = [];
		const execute: CommandExecutor = (command) => {
			calls.push(command[0] ?? "");
			return { stdout: command[0] === "pg_restore" ? "not an archive" : "", stderr: "" };
		};
		await expect(runDatabasePhases({
			dbUrl: "postgresql://postgres:postgres@127.0.0.1:54322/postgres", mode: "local", nativeLocal: true, dryRun: false,
			backupPath: join(directory, "bad.dump"), execute, preflightSql: "preflight", importSql: "import",
		})).rejects.toThrow("backup_archive_invalid");
		expect(calls).toEqual(["psql", "pg_dump", "pg_restore"]);
	});

	it("runs local dry-run as read-only preflight without backup or import", async () => {
		const directory = await temporaryDirectory();
		const calls: string[] = [];
		const execute: CommandExecutor = (command, _stdin) => { calls.push(command.join(" ")); return { stdout: "", stderr: "" }; };
		await runDatabasePhases({
			dbUrl: "postgresql://postgres:postgres@127.0.0.1:60000/postgres", mode: "local", dryRun: true,
			backupPath: join(directory, "must-not-exist.dump"), execute,
			preflightSql: "begin read only; select 1; commit;", importSql: "import", verificationSql: "verify",
		});
		expect(calls).toHaveLength(1);
		expect(await Bun.file(join(directory, "must-not-exist.dump")).exists()).toBe(false);
	});

	it("keeps credentials out of argv and validates a private six-table archive before DML", async () => {
		const directory = await temporaryDirectory();
		const backupPath = join(directory, "catalog.dump");
		const evidencePath = join(directory, "client-versions.json");
		const calls: string[] = [], passfiles: string[] = [];
		await runDatabasePhases({
			dbUrl: productionUrl, mode: "production", dryRun: false, backupPath,
			clientVersionEvidencePath: evidencePath, execute: successfulExecutor(calls, passfiles),
			preflightSql: "preflight", importSql: "import-with-atomic-postconditions", verificationSql: "post-commit-read-only",
		});
		expect(calls.map((call) => call.split(" ", 1)[0])).toEqual([
			"pg_dump", "pg_restore", "psql", "psql", "pg_dump", "pg_restore", "psql", "psql",
		]);
		expect(calls.join(" ")).not.toContain(productionPassword);
		expect(calls.find((call) => call.startsWith("pg_dump") && !call.includes("--version"))).toContain(
			expectedBackupTables.map((table) => `--table=public.${table}`).join(" "),
		);
		expect(new Set(passfiles).size).toBe(1);
		expect(await Bun.file(passfiles[0] ?? "").exists()).toBe(false);
		expect((await stat(backupPath)).mode & 0o777).toBe(0o600);
		expect(JSON.parse(await readFile(evidencePath, "utf8"))).toMatchObject({ requiredMajor: 17, projectRef: EXPECTED_PRODUCTION_PROJECT_REF });
	});

	it("rejects an unreadable or incomplete archive before import", async () => {
		const directory = await temporaryDirectory();
		for (const [name, listing] of [["unreadable", "not an archive"], ["incomplete", validArchiveListing.replace(/^.*curated_destination_catalog.*$/m, "")]] as const) {
			const calls: string[] = [];
			const execute = successfulExecutor(calls, []);
			const invalidExecutor: CommandExecutor = (command, stdin, environment) => {
				const result = execute(command, stdin, environment);
				return command[0] === "pg_restore" && command[1] !== "--version" ? { stdout: listing, stderr: "" } : result;
			};
			await expect(runDatabasePhases({
				dbUrl: productionUrl, mode: "production", dryRun: false,
				backupPath: join(directory, `${name}.dump`), clientVersionEvidencePath: join(directory, `${name}-versions.json`),
				execute: invalidExecutor, preflightSql: "preflight", importSql: "import", verificationSql: "verify",
			})).rejects.toThrow("backup_archive_invalid");
			expect(calls.filter((call) => call.startsWith("psql") && !call.includes("--version"))).toEqual(["psql --no-psqlrc --set ON_ERROR_STOP=1"]);
		}
	});

	it("requires PostgreSQL 17 clients and records the gate before connecting", async () => {
		const directory = await temporaryDirectory();
		const calls: string[] = [];
		const execute: CommandExecutor = (command) => {
			calls.push(command.join(" "));
			return { stdout: `${command[0]} (PostgreSQL) 14.17\n`, stderr: "" };
		};
		const evidencePath = join(directory, "must-not-exist.json");
		await expect(runDatabasePhases({
			dbUrl: productionUrl, mode: "production", dryRun: true, backupPath: "",
			clientVersionEvidencePath: evidencePath, execute,
			preflightSql: "preflight", importSql: "import", verificationSql: "verify",
		})).rejects.toThrow("postgres_client_version_invalid");
		expect(calls).toEqual(["pg_dump --version"]);
		expect(await Bun.file(evidencePath).exists()).toBe(false);
	});
});
