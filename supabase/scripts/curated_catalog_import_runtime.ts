import { existsSync } from "node:fs";
import { mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";

export const EXPECTED_PRODUCTION_PROJECT_REF = "cxtswiucbejfbiycotss" as const;
export const MUTATED_CATALOG_TABLES = [
	"country_catalog", "city_catalog", "city_aliases", "catalog_versions",
	"curated_country_catalog", "curated_destination_catalog",
] as const;
const PRODUCTION_POOLER_HOST = "aws-1-ap-northeast-1.pooler.supabase.com";
const REQUIRED_POSTGRES_MAJOR = 17;

type ImportMode = "local" | "production";
type Environment = Readonly<Record<string, string | undefined>>;
export type ImportOptions = { readonly mode: ImportMode; readonly dbUrl: string; readonly dryRun: boolean; readonly nativeLocal?: boolean };
type CommandResult = { readonly stdout: string | Uint8Array; readonly stderr: string };
export type CommandExecutor = (
	command: readonly string[], stdin?: string | Uint8Array, environment?: Environment,
) => CommandResult;
type DatabasePhases = ImportOptions & {
	readonly backupPath: string;
	readonly clientVersionEvidencePath?: string;
	readonly execute: CommandExecutor;
	readonly preflightSql: string;
	readonly importSql: string;
	readonly verificationSql?: string;
};
type BackupCommands = {
	readonly dump: readonly string[];
	readonly list: readonly string[];
	readonly listFromStdin: boolean;
};

export class CatalogRuntimeError extends Error {
	override readonly name = "CatalogRuntimeError";
	constructor(readonly code: string, message = code) { super(message); }
}

function fail(code: string): never { throw new CatalogRuntimeError(code); }

export function argumentValue(args: readonly string[], key: string): string | undefined {
	const exact = args.indexOf(key);
	const inline = args.find((value) => value.startsWith(`${key}=`));
	return exact >= 0 ? args[exact + 1] : inline?.slice(key.length + 1);
}

function productionDatabaseUrl(raw: string, projectRef: string): string {
	let url: URL;
	try { url = new URL(raw); } catch { fail("production_database_url_invalid"); }
	if (url.protocol !== "postgres:" && url.protocol !== "postgresql:") fail("production_database_url_invalid");
	const direct = url.hostname === `db.${projectRef}.supabase.co` && url.username === "postgres" && (url.port === "" || url.port === "5432");
	const pooler = url.hostname === PRODUCTION_POOLER_HOST && url.username === `postgres.${projectRef}` && url.port === "5432";
	if (!direct && !pooler) fail("production_database_identity_mismatch");
	if (url.pathname !== "/postgres" || !url.password) fail("production_database_url_invalid");
	const parameters = [...url.searchParams.keys()];
	if (parameters.length !== 1 || parameters[0] !== "sslmode" || url.searchParams.getAll("sslmode").length !== 1 || url.searchParams.get("sslmode") !== "verify-full") fail("production_database_tls_required");
	return raw;
}

export function parseImportOptions(args: readonly string[], environment: Environment): ImportOptions {
	const local = args.includes("--local-only"), production = args.includes("--production");
	if (local === production) fail("import_mode_invalid");
	const projectRef = argumentValue(args, "--project-ref"), confirmation = argumentValue(args, "--confirm-project-ref");
	if (local) {
		if (projectRef !== undefined || confirmation !== undefined) fail("arguments_invalid");
		const dbUrl = environment.CURATED_CATALOG_DB_URL;
		if (!dbUrl) fail("local_database_url_missing");
		let parsed: URL;
		try { parsed = new URL(dbUrl); } catch { fail("local_database_url_invalid"); }
		if (!["localhost", "127.0.0.1"].includes(parsed.hostname)) fail("local_database_remote");
		const dryRun = args.includes("--dry-run");
		if (environment.SUPABASE_EXPERIMENTAL_STACK_ENABLED !== "1") return { mode: "local", dbUrl, dryRun };
		const owned = (parsed.protocol === "postgres:" || parsed.protocol === "postgresql:") && /^[1-9]\d{0,4}$/.test(parsed.port)
			&& parsed.pathname === "/postgres" && parsed.search === "" && parsed.hash === "";
		if (!owned) fail("local_native_database_url_invalid");
		return { mode: "local", dbUrl, dryRun, nativeLocal: true };
	}
	if (projectRef !== EXPECTED_PRODUCTION_PROJECT_REF || confirmation !== projectRef) fail("production_confirmation_required");
	const raw = environment.CURATED_CATALOG_PRODUCTION_DB_URL;
	if (!raw) fail("production_database_url_missing");
	return { mode: "production", dbUrl: productionDatabaseUrl(raw, projectRef), dryRun: args.includes("--dry-run") };
}

function text(output: string | Uint8Array): string {
	return typeof output === "string" ? output : new TextDecoder().decode(output);
}

async function verifyProductionClients(options: DatabasePhases): Promise<void> {
	const evidencePath = options.clientVersionEvidencePath;
	if (!evidencePath) fail("client_version_evidence_required");
	const versions: Record<string, string> = {};
	for (const executable of ["pg_dump", "pg_restore", "psql"] as const) {
		const version = text(options.execute([executable, "--version"]).stdout).trim();
		if (Number(version.match(/\(PostgreSQL\) (\d+)/)?.[1]) !== REQUIRED_POSTGRES_MAJOR) fail("postgres_client_version_invalid");
		versions[executable] = version;
	}
	if (existsSync(evidencePath)) fail("client_version_evidence_exists");
	await mkdir(dirname(evidencePath), { recursive: true });
	await writeFile(evidencePath, `${JSON.stringify({ requiredMajor: REQUIRED_POSTGRES_MAJOR, projectRef: EXPECTED_PRODUCTION_PROJECT_REF, versions }, null, 2)}\n`, { flag: "wx", mode: 0o600 });
}

function escapePassfile(value: string): string { return value.replaceAll("\\", "\\\\").replaceAll(":", "\\:"); }

async function connectionEnvironment(options: DatabasePhases): Promise<{ readonly environment: Environment; readonly directory: string }> {
	const url = new URL(options.dbUrl);
	const directory = await mkdtemp(join(process.env.TMPDIR ?? "/tmp", "curated-catalog-connection-"));
	const passfile = join(directory, "pgpass");
	await writeFile(passfile, `${[url.hostname,url.port || "5432",url.pathname.slice(1),decodeURIComponent(url.username),decodeURIComponent(url.password)].map(escapePassfile).join(":")}\n`, { flag: "wx", mode: 0o600 });
	return { directory, environment: {
		PGHOST: url.hostname, PGPORT: url.port || "5432", PGDATABASE: url.pathname.slice(1),
		PGUSER: decodeURIComponent(url.username), PGPASSFILE: passfile,
		PGSSLMODE: options.mode === "production" ? "verify-full" : "disable",
		PGAPPNAME: "moyeo-curated-catalog-importer",
	} };
}

function backupCommands(options: DatabasePhases, environment: Environment): BackupCommands {
	const tables = MUTATED_CATALOG_TABLES.map((table) => `--table=public.${table}`);
	if (options.mode === "production" || options.nativeLocal) return {
		dump: ["pg_dump", "--format=custom", ...tables], list: ["pg_restore", "--list", options.backupPath], listFromStdin: false,
	};
	const containers = text(options.execute(["docker", "ps", "--filter", `publish=${environment.PGPORT ?? "5432"}`, "--format", "{{.Names}}"]).stdout).trim()
		.split(/\r?\n/).filter((name) => name.startsWith("supabase_db_"));
	if (containers.length !== 1) fail("local_database_container_not_found");
	const container = containers[0] ?? fail("local_database_container_not_found");
	return {
		dump: ["docker", "exec", container, "pg_dump", "-U", environment.PGUSER ?? "postgres", "-d", environment.PGDATABASE ?? "postgres", "--format=custom", ...tables],
		list: ["docker", "exec", "-i", container, "pg_restore", "--list"], listFromStdin: true,
	};
}

function validateArchiveListing(output: string | Uint8Array): void {
	const tables = new Set([...text(output).matchAll(/TABLE DATA public ([a-z_]+) /g)].map((match) => match[1]));
	if (tables.size !== MUTATED_CATALOG_TABLES.length || MUTATED_CATALOG_TABLES.some((table) => !tables.has(table))) fail("backup_archive_invalid");
}

export async function runDatabasePhases(options: DatabasePhases): Promise<void> {
	if (options.mode === "production") await verifyProductionClients(options);
	const connection = await connectionEnvironment(options);
	try {
		const psql = ["psql", "--no-psqlrc", "--set", "ON_ERROR_STOP=1"] as const;
		options.execute(psql, options.preflightSql, connection.environment);
		if (options.dryRun) return;
		if (existsSync(options.backupPath)) fail("backup_path_exists");
		const commands = backupCommands(options, connection.environment);
		const backup = options.execute(commands.dump, undefined, connection.environment);
		await mkdir(dirname(options.backupPath), { recursive: true });
		try { await writeFile(options.backupPath, backup.stdout, { flag: "wx", mode: 0o600 }); }
		catch (error) {
			if (error instanceof Error && "code" in error && error.code === "EEXIST") fail("backup_path_exists");
			throw error;
		}
		const listing = options.execute(commands.list, commands.listFromStdin ? backup.stdout : undefined);
		validateArchiveListing(listing.stdout);
		options.execute(psql, options.importSql, connection.environment);
		if (options.verificationSql) options.execute(psql, options.verificationSql, connection.environment);
	} finally { await rm(connection.directory, { recursive: true, force: true }); }
}
