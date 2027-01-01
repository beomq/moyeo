// Local-only QA lane. Never fall back to the checkout's linked Supabase project.
// The ownership boundary encloses the complete start -> seed -> dispose lifecycle.
import {
	cpSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync,
	rmSync, writeFileSync,
} from "node:fs";
import { basename, join, resolve } from "node:path";
import { createClient } from "@supabase/supabase-js";
import { z } from "zod";
import {
	LOCAL_SUPABASE_WORKDIR_ENV, LocalStatusError, readLocalSupabaseStatus,
	type LocalSupabaseStatus,
} from "../tests/integration/local_supabase_status";
import {
	clientOptions, createSyntheticUser, HarnessSetupError, signInSyntheticUser, type SyntheticUser,
} from "../tests/integration/privacy_test_support";
import { parseCuratedCountries } from "./import_curated_destination_catalog";
import { itineraryCatalogIntact, seedItineraryCatalog } from "./moyeo_qa_catalog";
import { nativeActor, nativeDefines } from "../tests/integration/moyeo_native_config";
import { runDatabaseTests } from "./database_runner";

const repo = realpathSync(resolve(import.meta.dir, "../.."));
const lanePattern = /^(?:\d{2}|native)$/;
const marker = ".moyeo-qa.json";
const privateFile = { mode: 0o600, flag: "wx" } as const;
const port = z.int().min(1024).max(65535);
const ownerSchema = z.strictObject({
	version: z.literal(1), repo: z.literal(repo), run: z.string().regex(/^[a-f0-9]{24}$/),
	workdir: z.string(), inode: z.string(), lane: z.string().regex(lanePattern),
	projectId: z.string(), apiPort: port, dbPort: port, shadowPort: port,
	configHash: z.string(), nativeRuntime: z.boolean(),
	upgrade: z.literal("before").optional(),
}).readonly();
type Owner = z.infer<typeof ownerSchema>;
type Stack = Owner & LocalSupabaseStatus & { readonly databaseUrl: URL };

class QaError extends Error {
	override readonly name = "QaError";
}

function requireQa(condition: unknown, code: string): asserts condition {
	if (!condition) throw new QaError(code);
}

function digest(text: string) {
	return new Bun.CryptoHasher("sha256").update(text).digest("hex");
}

// Reserve all three sockets together. Never "try another" port for the simulator:
// its two are fixed in the app, below the range that outgoing connections take.
function reservePorts(lane: string, expected?: Owner) {
	const listeners: Bun.TCPSocketListener<undefined>[] = [];
	function bind(requested = 0): number {
		const listener = Bun.listen<undefined>({
			hostname: "127.0.0.1", port: requested, socket: { data(socket) { socket.end(); } },
		});
		listeners.push(listener);
		return listener.port;
	}
	try {
		return {
			apiPort: bind(expected?.apiPort ?? (lane === "native" ? 26321 : 0)),
			dbPort: bind(expected?.dbPort ?? (lane === "native" ? 26322 : 0)),
			shadowPort: bind(expected?.shadowPort),
		};
	} catch (error) {
		if (error instanceof Error && "code" in error && error.code === "EADDRINUSE") {
			throw new QaError("port_unavailable");
		}
		throw error;
	} finally {
		for (const listener of listeners) listener.stop(true);
	}
}

export async function stageQaWorkspace(lane: string, mode: "current" | "before" = "current"): Promise<Owner> {
	const before = mode === "before";
	requireQa(lanePattern.test(lane) && !(before && lane === "native"), "invalid_lane");
	const nativeRuntime = Bun.env.SUPABASE_EXPERIMENTAL_STACK_ENABLED === "1";
	const run = crypto.randomUUID().replaceAll("-", "").slice(0, 24);
	const projectId = `moyeo-qa-${run}-${lane}`;
	const ports = reservePorts(lane);
	const source = join(repo, "supabase");
	const config = readFileSync(join(source, "config.toml"), "utf8")
		.replace(/^project_id = .*$/m, `project_id = "${projectId}"`)
		.replace(/^port = 54321$/m, `port = ${ports.apiPort}`)
		.replace(/^port = 54322$/m, `port = ${ports.dbPort}`)
		.replace(/^shadow_port = 54320$/m, `shadow_port = ${ports.shadowPort}`);
	requireQa(z.object({
		project_id: z.literal(projectId), api: z.object({ port: z.literal(ports.apiPort) }),
		db: z.object({ port: z.literal(ports.dbPort), shadow_port: z.literal(ports.shadowPort) }),
	}).safeParse(Bun.TOML.parse(config)).success, "unsupported_source_config");

	const workdir = mkdtempSync(`/tmp/${projectId}-`);
	try {
		const target = join(workdir, "supabase");
		mkdirSync(target);
		if (before) {
			mkdirSync(join(target, "migrations"));
			stageSql(workdir, baselineFiles());
		}
		for (const name of before ? ["functions"] : ["migrations", "functions"]) {
			cpSync(join(source, name), join(target, name), {
				recursive: true,
				filter(path) {
					requireQa(!lstatSync(path).isSymbolicLink(), "linked_source");
					return basename(path) !== ".temp" && !basename(path).startsWith(".env");
				},
			});
		}
		writeFileSync(join(target, "config.toml"), config, privateFile);
		const owner = ownerSchema.parse({
			version: 1, repo, run, workdir, lane, projectId, ...ports, nativeRuntime,
			...(before ? { upgrade: "before" } : {}),
			inode: String(lstatSync(workdir).ino), configHash: digest(config),
		});
		const text = JSON.stringify(owner);
		writeFileSync(join(workdir, marker), text, privateFile);
		// A copied or edited marker alone is not a grant to stop/delete a stack.
		writeFileSync(`${workdir}.owner`, digest(text), privateFile);
		return owner;
	} catch (error) {
		rmSync(workdir, { recursive: true });
		throw error;
	}
}

function ownedFile(path: string) {
	const file = lstatSync(path);
	requireQa(file.isFile() && file.uid === process.getuid?.() && file.nlink === 1 &&
		(file.mode & 0o077) === 0 && file.size < 65_536, "foreign_workdir");
	return readFileSync(path, "utf8");
}

function readOwner(workdir: string | undefined): Owner {
	requireQa(workdir, "MOYEO_LOCAL_SUPABASE_WORKDIR_required");
	try {
		const match = /^\/tmp\/(moyeo-qa-[a-f0-9]{24}-(?:\d{2}|native))-[A-Za-z0-9]{6}$/.exec(workdir);
		requireQa(match, "foreign_workdir");
		const root = lstatSync(workdir);
		const target = join(workdir, "supabase");
		requireQa(root.isDirectory() && root.uid === process.getuid?.() && (root.mode & 0o077) === 0 &&
			realpathSync(target) === join(realpathSync("/tmp"), basename(workdir), "supabase"), "foreign_workdir");
		const text = ownedFile(join(workdir, marker));
		requireQa(digest(text) === ownedFile(`${workdir}.owner`), "foreign_workdir");
		const owner = ownerSchema.parse(JSON.parse(text));
		requireQa(owner.workdir === workdir && owner.inode === String(root.ino) &&
			owner.projectId === match[1] && owner.projectId === `moyeo-qa-${owner.run}-${owner.lane}` &&
			owner.configHash === digest(ownedFile(join(target, "config.toml"))) &&
			![".env", ".temp/project-ref", ".temp/linked-project.json"].some((name) => existsSync(join(target, name))),
			"foreign_workdir");
		return owner;
	} catch (error) {
		if (error instanceof Error) throw new QaError("foreign_workdir");
		throw error;
	}
}

export function withOwnedStack<T>(
	workdir: string | undefined,
	statusFor: (owner: Owner) => LocalSupabaseStatus,
	action: (stack: Stack) => T,
): T {
	const owner = readOwner(workdir);
	const status = statusFor(owner);
	const { apiUrl, databaseUrl: db } = status;
	requireQa(["127.0.0.1", "localhost"].includes(apiUrl.hostname) &&
		apiUrl.href === `http://${apiUrl.hostname}:${owner.apiPort}/`, "foreign_api");
	requireQa(db && ["postgres:", "postgresql:"].includes(db.protocol) &&
		["127.0.0.1", "localhost"].includes(db.hostname) && db.port === String(owner.dbPort) &&
		db.username === "postgres" && db.password && db.pathname === "/postgres" &&
		!/[?#]/.test(db.href), "foreign_database");
	return action({ ...owner, ...status, databaseUrl: db });
}

// Do not inherit PGHOSTADDR, PGSERVICE, project links, credentials or proxy overrides.
function command(code: string, argv: string[], input: {
	readonly env?: Readonly<Record<string, string>>;
	readonly sql?: string;
} = {}) {
	const { PATH, HOME, SUPABASE_HOME, SUPABASE_EXPERIMENTAL_STACK_ENABLED, DENO_DIR } = Bun.env;
	const result = Bun.spawnSync(argv, {
		cwd: repo, stdout: "pipe", stderr: "pipe", timeout: code === "stack_start" ? 600_000 : 120_000,
		env: { PATH, HOME, SUPABASE_HOME, SUPABASE_EXPERIMENTAL_STACK_ENABLED, DENO_DIR,
			DO_NOT_TRACK: "1", ...input.env },
		stdin: input.sql === undefined ? "ignore" : Buffer.from(input.sql),
	});
	if (code === "database_test" && result.exitCode !== 0) {
		return `${result.stdout.toString()}\nBail out! SQL test aborted`;
	}
	requireQa(result.exitCode === 0, code);
	return result.stdout.toString().trim();
}

function supabase(owner: Owner, code: string, args: string[]) {
	return command(code, ["supabase", ...args, "--workdir", realpathSync(owner.workdir),
		...(owner.nativeRuntime ? ["--output-format", "json"] : [])]);
}

function preflight(native: boolean) {
	requireQa(native === (Bun.env.SUPABASE_EXPERIMENTAL_STACK_ENABLED === "1"), "runtime_mismatch");
	requireQa(!Bun.env.SUPABASE_STACK && !Bun.env.SUPABASE_WORKDIR, "stack_override");
	for (const name of ["supabase", "psql", ...(native ? ["pg_dump", "pg_restore"] : ["docker"])]) {
		requireQa(Bun.which(name), `missing_${name}`);
	}
	if (!native) {
		requireQa(!Bun.env.DOCKER_HOST && !Bun.env.DOCKER_CONTEXT &&
			command("docker_context", ["docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"])
				.startsWith("unix:///"), "local_docker_required");
	}
}

// Managed stacks share the name "default" across workdirs. Only a full ID
// returned for our exact project root may be used for stop/destroy.
function nativeStack(owner: Owner) {
	const result = supabase(owner, "stack_list", ["stack", "list"]);
	const { stacks } = z.object({ stacks: z.array(z.object({
		id: z.string(), project_root: z.string(), runtime: z.string(), name: z.string(),
	})) }).parse(JSON.parse(result));
	const matches = stacks.filter((row) => row.project_root === realpathSync(owner.workdir) ||
		row.project_root === owner.workdir);
	if (!matches.length) return undefined;
	const [row] = matches;
	requireQa(matches.length === 1 && row && row.runtime === "native" && row.name === "default" &&
		/^[a-f0-9]{64}$/.test(row.id), "foreign_stack");
	return row.id;
}

function dockerResources(owner: Owner) {
	const resources = [["ps", "-a"], ["volume", "ls"], ["network", "ls"]];
	return resources.flatMap((args) => command("docker_list", [
		"docker", ...args, "--filter", `name=_${owner.projectId}$`, "--format",
		args[0] === "ps" ? "{{.Names}}" : "{{.Name}}",
	]).split("\n")).filter(Boolean);
}

function requireAbsent(owner: Owner) {
	requireQa(owner.nativeRuntime ? !nativeStack(owner) : dockerResources(owner).length === 0, "stack_present");
}

function localStatus(owner: Owner) {
	preflight(owner.nativeRuntime);
	if (owner.nativeRuntime) {
		requireQa(nativeStack(owner) === ownedFile(join(owner.workdir, ".stack-id")), "foreign_stack");
	} else {
		const resources = dockerResources(owner);
		requireQa(resources.includes(`supabase_db_${owner.projectId}`) &&
			resources.includes(`supabase_kong_${owner.projectId}`), "foreign_stack");
	}
	requireQa(Bun.env[LOCAL_SUPABASE_WORKDIR_ENV] === owner.workdir, "foreign_workdir");
	const status = readLocalSupabaseStatus();
	requireQa((status.management === "managed_stack") === owner.nativeRuntime, "runtime_mismatch");
	return status;
}

function start(owner: Owner) {
	requireAbsent(owner);
	reservePorts(owner.lane, owner);
	supabase(owner, "stack_start", ["start", ...(owner.nativeRuntime
		? ["--runtime", "native", "--eager", "-x", "studio,analytics,realtime"] : [])]);
	if (owner.nativeRuntime) {
		const id = nativeStack(owner);
		requireQa(id, "missing_native_stack");
		writeFileSync(join(owner.workdir, ".stack-id"), id, privateFile);
	}
}

function psql(stack: Stack, code: string, sql: string) {
	return command(code, ["psql", "--no-psqlrc", "-wqtA", "--set", "ON_ERROR_STOP=1"], {
		env: {
			PGHOST: "127.0.0.1", PGPORT: String(stack.dbPort), PGDATABASE: "postgres",
			PGUSER: stack.databaseUrl.username, PGPASSWORD: decodeURIComponent(stack.databaseUrl.password),
			PGSSLMODE: "disable", PGCONNECT_TIMEOUT: "5",
		},
		sql,
	});
}

const cutoff = "202612210001";
const migrationDir = "supabase/migrations";

function checkedFiles(names: string[]) {
	const versions = names.map((name) => name.slice(0, 12));
	requireQa(names.length && names.every((name) => /^\d{12}_[\w-]+\.sql$/.test(name)) &&
		new Set(versions).size === names.length, "invalid_migration_set");
	return names.sort();
}

function baselineFiles() {
	const tracked = command("tracked_migrations", ["git", "ls-files", "-z", "--", `${migrationDir}/*.sql`]);
	return checkedFiles(tracked.split("\0").filter(Boolean).map((path) => path.slice(migrationDir.length + 1))
		.filter((name) => name.slice(0, 12) < cutoff));
}

function migrationBytes(root: string, name: string) {
	const dir = join(root, migrationDir);
	const path = join(dir, name);
	requireQa(realpathSync(dir) === join(realpathSync(root), migrationDir) &&
		lstatSync(path).isFile(), "linked_migration");
	return readFileSync(path);
}

function stageSql(workdir: string, files: readonly string[]) {
	const dir = join(workdir, migrationDir);
	requireQa(realpathSync(dir) === join(realpathSync(workdir), migrationDir), "linked_migration");
	for (const name of files) writeFileSync(join(dir, name), migrationBytes(repo, name), privateFile);
}

function migrate(stack: Stack) {
	supabase(stack, "migration_up", ["migration", "up", ...(stack.nativeRuntime ? [] : ["--local"])]);
}

function migrateEmptyStack(stack: Stack) {
	migrate(stack);
	const migrations = readdirSync(join(stack.workdir, "supabase/migrations"))
		.flatMap((name) => name.match(/^(\d+)_.*\.sql$/)?.slice(1) ?? []).sort();
	const versions = psql(stack, "migration_check", `
		select string_agg(version, ',' order by version) from supabase_migrations.schema_migrations
		where not exists (select from auth.users) and not exists (select from public.trips)
			and not exists (select from public.city_catalog);
	`);
	requireQa(migrations.length && versions === migrations.join(","), "expected_empty_migrated_database");
}

function checkUpgrade(stack: Stack, files: readonly string[]) {
	const staged = readdirSync(join(stack.workdir, migrationDir)).sort();
	requireQa(staged.length === files.length && files.every((name, i) => staged[i] === name &&
		migrationBytes(repo, name).equals(migrationBytes(stack.workdir, name))), "stale_migrations");
	const versions = psql(stack, "upgrade_ledger", `
		select string_agg(version, ',' order by version) from supabase_migrations.schema_migrations;
	`);
	requireQa(versions === files.map((name) => name.slice(0, 12)).join(","), "unexpected_upgrade_ledger");
	return digest(JSON.stringify([stack.run, ownedFile(join(stack.workdir, ".stack-id")), versions]));
}

function applyPending() {
	withOwnedStack(Bun.env[LOCAL_SUPABASE_WORKDIR_ENV], (owner) => {
		requireQa(owner.upgrade === "before" && owner.nativeRuntime && owner.lane !== "native",
			"upgrade_owner_required");
		return localStatus(owner);
	}, (stack) => {
		const before = baselineFiles();
		const receipt = ownedFile(join(stack.workdir, ".upgrade-ready"));
		requireQa(receipt === checkUpgrade(stack, before), "stale_upgrade");
		const pending = checkedFiles(readdirSync(join(repo, migrationDir))
			.filter((name) => name.endsWith(".sql") && name.slice(0, 12) >= cutoff));
		requireQa(pending[0]?.startsWith(`${cutoff}_`), "missing_upgrade_start");
		// Exclusive, single attempt. After partial application only verified disposal is safe.
		writeFileSync(join(stack.workdir, ".upgrade-started"), receipt, privateFile);
		stageSql(stack.workdir, pending);
		migrate(stack);
		checkUpgrade(stack, [...before, ...pending]);
	});
}

const roles = ["owner", "editor", "viewer", "outsider", "raw", "goseong", "many"] as const;
type Actors = Readonly<Record<typeof roles[number], string>>;
const reference = z.object({ trip: z.uuid(), city: z.uuid(), identity: z.uuid(), stop: z.uuid() });

function seedTrips(stack: Stack, actors: Actors) {
	const city = crypto.randomUUID();
	const ids = psql(stack, "trip_fixture", `
		begin;
		${seedItineraryCatalog}
		update public.profiles set name = '동명이인' where id in ('${actors.editor}', '${actors.viewer}');
		insert into public.country_catalog(iso2,name_en,default_currency) values ('AF','Afghanistan','AFN');
		insert into public.city_catalog(city_id,source,source_city_id,country_iso2,name,name_ascii,
			latitude,longitude,timezone,catalog_version)
		values ('${city}','manual_verified','qa-kabul','AF','Kabul','Kabul',34.53,69.17,'Asia/Kabul','qa');
		set local request.jwt.claim.sub = '${actors.owner}';
		do $$
		declare
			trip uuid; destination uuid; sizes integer[] := array[1,999,1000,1001,0];
			members uuid[]; amounts bigint[];
		begin
			for i in 1..20 loop
				trip := public.create_trip_with_owner('QA ' || i,current_date-1,current_date+1,'','KRW','');
				if i <= 4 then
					insert into public.trip_members(trip_id,user_id,role,status,joined_at)
					values (trip,'${actors.editor}','editor','accepted',now());
				end if;
				members := array[auth.uid(),'${actors.editor}'::uuid];
				if i = 1 then
					insert into public.trip_members(trip_id,user_id,role,status,joined_at)
					values (trip,'${actors.viewer}','viewer','accepted',now());
					members := array_append(members,'${actors.viewer}'::uuid);
					destination := public.confirm_destination_identity(trip,'${city}','AF',null,'Kabul',null,'catalog');
					perform public.upsert_trip_stop(null,trip,destination,0,null,null,'Asia/Kabul','visit');
				end if;
				amounts := array_fill(10000::bigint,array[cardinality(members)]);
				for n in 1..coalesce(sizes[i],0) loop
					perform public.create_expense_v2(trip,null,null,'QA ' || n,
						10000*cardinality(members),'KRW',10000*cardinality(members),1,'same_currency',
						null,null,null,null,auth.uid(),current_date,null,'shared',members,amounts,'qa:' || i || ':' || n);
				end loop;
			end loop;
		end $$;
		select json_build_object('trip',s.trip_id,'city',d.city_id,'identity',d.id,'stop',s.id)
		from public.destination_identities d join public.trip_stops s on s.destination_id=d.id
		where d.city_id='${city}';
		commit;
	`);
	return reference.parse(JSON.parse(ids));
}

function importCatalog(stack: Stack, original: z.infer<typeof reference>) {
	const countries = parseCuratedCountries(readFileSync(join(repo, "supabase/data/curated/country-currencies-final.csv"), "utf8"));
	const currencies = countries.map((c) => `('${c.defaultCurrency}',${c.minorUnits})`).join(",");
	requireQa(countries.length === 87 && psql(stack, "currency_check", `
		select count(*) from (values ${currencies}) as required(code,exponent)
		join public.currency_catalog using(code,exponent) where active;
	`) === "87", "currency_catalog_mismatch");
	const backup = join(stack.workdir, "curated-before.dump");
	requireQa(!existsSync(backup), "backup_exists");
	command("curated_import", [process.execPath, "--no-env-file", "run",
		"supabase/scripts/import_curated_destination_catalog.ts", "--local-only", "--backup", backup], {
		env: { CURATED_CATALOG_DB_URL: stack.databaseUrl.href, TMPDIR: stack.workdir,
			[LOCAL_SUPABASE_WORKDIR_ENV]: stack.workdir },
	});
	requireQa(lstatSync(backup).isFile() && lstatSync(backup).size > 0, "missing_backup");
	requireQa(psql(stack, "catalog_check", `
		select (select count(*) from public.curated_country_catalog)=87
			and (select count(*) from public.curated_destination_catalog)=1023
			and ${itineraryCatalogIntact}
			and (select count(*) from public.destination_identities where country_iso2='AF' and city_name='Kabul')=1
			and (select count(*) from public.trip_stops where destination_id='${original.identity}')=1
			and exists(select from public.trip_stops s join public.destination_identities d on d.id=s.destination_id
				join public.city_catalog c using(city_id) where s.trip_id='${original.trip}' and s.id='${original.stop}'
				and d.id='${original.identity}' and c.city_id='${original.city}' and c.country_iso2='AF' and c.name='Kabul');
	`) === "t", "catalog_reference_mismatch");
}

function seedVisits(stack: Stack, actors: Actors) {
	psql(stack, "visit_fixture", `
		begin;
		set local request.jwt.claim.sub = '${actors.owner}';
		select public.create_my_quick_visit_journey(array_agg(city_id),'qa-japan')
			from public.curated_destination_catalog where country_iso2='JP' and name_ko in ('도쿄','요코하마','교토','오사카');
		set local request.jwt.claim.sub = '${actors.editor}';
		select public.create_my_quick_visit_journey(array_agg(city_id),'qa-sg')
			from public.curated_destination_catalog where country_iso2='SG' and name_ascii='Downtown Core';
		set local request.jwt.claim.sub = '${actors.viewer}';
		select public.set_my_quick_city_visit_count(city_id,1,'qa-legacy')
			from public.curated_destination_catalog where country_iso2='JP' and name_ko='도쿄';
		set local request.jwt.claim.sub = '${actors.raw}';
		select public.create_manual_visit(null,'unknown',null,null,
			'[{"country_iso2":"KR","raw_label":"직접 입력"}]'::jsonb,'qa-raw');
		set local request.jwt.claim.sub = '${actors.goseong}';
		select public.create_my_quick_visit_journey(array_agg(city_id),'qa-goseong')
			from public.curated_destination_catalog where country_iso2='KR' and name_ko='고성군';
		set local request.jwt.claim.sub = '${actors.many}';
		select public.create_manual_visit(null,'unknown',null,null,jsonb_agg(to_jsonb(dest)),'qa-many')
			from (select country_iso2,city_id from public.curated_destination_catalog order by city_id limit 1001) dest;
		commit;
	`);
}

async function prepareFixture(stack: Stack) {
	const localFetch = (input: string | Request | URL, init?: RequestInit) => {
		const url = new URL(input instanceof Request ? input.url : input);
		requireQa(url.origin === stack.apiUrl.origin, "foreign_api");
		return fetch(input, { ...init, redirect: "error", signal: AbortSignal.timeout(15_000) });
	};
	const options = {
		...clientOptions,
		global: { fetch: Object.assign(localFetch, { preconnect: fetch.preconnect }) },
	};
	const admin = createClient(stack.apiUrl.origin, stack.serviceRoleKey, options);
	const client = createClient(stack.apiUrl.origin, stack.anonKey, options);
	const anonymous = await client.rpc("list_curated_destination_countries");
	requireQa([401, 403].includes(anonymous.status), "anonymous_access");
	const users = new Map<typeof roles[number], SyntheticUser>();
	for (const role of roles) {
		const user = await createSyntheticUser(admin, `qa-${role}-${stack.run.slice(0, 6)}`, crypto.randomUUID());
		users.set(role, user);
		if (role === "owner") await signInSyntheticUser(client, user.credentials);
	}
	const actors = z.record(z.enum(roles), z.uuid()).parse(
		Object.fromEntries([...users].map(([role, user]) => [role, user.id])),
	);
	const kabul = seedTrips(stack, actors);
	const fixture = JSON.stringify({
		version: 1, users: Object.fromEntries(users), kabul,
	});
	writeFileSync(join(stack.workdir, "qa-fixture.json"), fixture, privateFile);
	importCatalog(stack, kabul);
	seedVisits(stack, actors);
	const hidden = await client.rpc("browse_curated_destinations", { p_country_iso2: "AF", p_limit: 5 });
	requireQa(hidden.status === 200 && Array.isArray(hidden.data) && hidden.data.length === 0, "kabul_visible");
	const countries = await client.rpc("list_curated_destination_countries");
	requireQa(countries.status === 200 && countries.data?.length === 87, "country_count");
	if (stack.lane === "native") {
		writeFileSync(join(stack.workdir, ".native-ready"), nativeReceipt(stack, fixture), privateFile);
	}
}

function nativeReceipt(stack: Stack, fixture: string) {
	return digest(JSON.stringify([stack.run, stack.anonKey, fixture]));
}

function nativeConfig(args: readonly string[]) {
	const actor = nativeActor.safeParse(args.length === 0 ? "owner" : args[1]);
	requireQa(actor.success && (!args.length || (args.length === 2 && args[0] === "--actor")),
		"invalid_native_actor");
	return withOwnedStack(Bun.env[LOCAL_SUPABASE_WORKDIR_ENV], (owner) => {
		requireQa(owner.lane === "native", "native_lane_required");
		return localStatus(owner);
	}, (stack) => {
		const fixture = ownedFile(join(stack.workdir, "qa-fixture.json"));
		requireQa(ownedFile(join(stack.workdir, ".native-ready")) === nativeReceipt(stack, fixture),
			"stale_native_fixture");
		requireQa(stack.anonKey !== stack.serviceRoleKey, "invalid_client_key");
		const config = nativeDefines(stack, fixture, actor.data);
		requireQa(config, "unsafe_native_config");
		const path = join(stack.workdir, `native-${crypto.randomUUID()}.json`);
		writeFileSync(path, JSON.stringify(config), privateFile);
		requireQa((lstatSync(path).mode & 0o777) === 0o600, "invalid_config_mode");
		return path;
	});
}

function removeWorkspace(owner: Owner) {
	requireQa(readOwner(owner.workdir).inode === owner.inode, "foreign_workdir");
	rmSync(owner.workdir, { recursive: true });
	rmSync(`${owner.workdir}.owner`);
	requireQa(!existsSync(owner.workdir) && !existsSync(`${owner.workdir}.owner`), "workspace_residue");
}

function dispose(stack: Stack) {
	if (stack.nativeRuntime) {
		const id = ownedFile(join(stack.workdir, ".stack-id"));
		requireQa(nativeStack(stack) === id, "foreign_stack");
		supabase(stack, "stack_stop", ["stack", "stop", "--stack", id]);
		requireQa(nativeStack(stack) === id, "foreign_stack");
		supabase(stack, "stack_destroy", ["stack", "destroy", "--stack", id, "--yes"]);
	} else {
		supabase(stack, "stack_stop", ["stop", "--no-backup"]);
	}
	requireAbsent(stack);
	reservePorts(stack.lane, stack);
	removeWorkspace(stack);
}

function safeError(error: unknown): string {
	if (error instanceof QaError) return error.message;
	if (error instanceof LocalStatusError) return error.reason;
	if (error instanceof HarnessSetupError) return error.stage;
	if (error instanceof z.ZodError || error instanceof SyntaxError) return "unexpected_response";
	return "local_operation_failed";
}

async function prepare(lane: string, mode: "current" | "before" | "ci") {
	requireQa(lanePattern.test(lane), "invalid_lane");
	requireQa(mode === "current" || Bun.env.SUPABASE_EXPERIMENTAL_STACK_ENABLED === "1", "native_runtime_required");
	preflight(Bun.env.SUPABASE_EXPERIMENTAL_STACK_ENABLED === "1");
	// The named ports are free but not held until the stack listens, so an outgoing
	// connection can take one in between. Only these two codes, which mean the failed
	// attempt left nothing behind, allow another. The simulator's ports never change.
	for (let attempt = 1; ; attempt++) {
		try {
			return await prepareStack(lane, mode);
		} catch (error) {
			const portLost = error instanceof QaError && ["port_unavailable", "stack_start"].includes(error.message);
			if (!portLost || lane === "native" || attempt === 3) throw error;
			console.error(`moyeo_qa: ${error.message} (attempt ${attempt} of 3)`);
		}
	}
}

async function prepareStack(lane: string, mode: "current" | "before" | "ci") {
	const owner = await stageQaWorkspace(lane, mode === "ci" ? "current" : mode);
	Bun.env[LOCAL_SUPABASE_WORKDIR_ENV] = owner.workdir;
	try {
		start(readOwner(owner.workdir));
		await withOwnedStack(owner.workdir, localStatus, async (stack) => {
			migrateEmptyStack(stack);
			if (mode === "ci") {
				const failures = runDatabaseTests(repo, (sql) => psql(stack, "database_test", sql));
				for (const failure of failures) console.error(`pgTAP failure: ${failure}`);
				requireQa(failures.length === 0, "database_tests_failed");
			}
			if (stack.upgrade === "before") {
				writeFileSync(join(stack.workdir, ".upgrade-ready"), checkUpgrade(stack, baselineFiles()), privateFile);
			} else {
				await prepareFixture(stack);
			}
		});
		return owner.workdir;
	} catch (error) {
		// A partial start is not permission to stop an unidentified stack.
		try {
			const current = readOwner(owner.workdir);
			if (current.nativeRuntime ? nativeStack(current) : dockerResources(current).length) {
				withOwnedStack(current.workdir, localStatus, dispose);
			} else {
				removeWorkspace(current);
			}
		} catch (cleanupError) {
			throw new QaError(`${safeError(error)}; cleanup=${safeError(cleanupError)}; retained ${owner.workdir}`);
		}
		throw error;
	}
}

async function main(args: readonly string[]) {
	const [action, option, lane] = args;
	if (action === "prepare-ci" && args.length === 3 && option === "--lane" && lane) {
		console.log(await prepare(lane, "ci"));
		return;
	}
	if ((action === "prepare" || action === "prepare-before") && args.length === 3 && option === "--lane" && lane) {
		console.log(await prepare(lane, action === "prepare-before" ? "before" : "current"));
		return;
	}
	if (action === "apply-pending" && args.length === 1) return applyPending();
	if (action === "native-config") {
		console.log(nativeConfig(args.slice(1)));
		return;
	}
	requireQa(args.length === 1 && (action === "verify-owner" || action === "dispose"),
		"usage: prepare --lane NN|native, prepare-ci --lane NN, prepare-before --lane NN, apply-pending, verify-owner, native-config [--actor owner|editor|viewer], dispose");
	withOwnedStack(Bun.env[LOCAL_SUPABASE_WORKDIR_ENV], localStatus, (stack) => {
		if (action === "dispose") dispose(stack);
	});
}

if (import.meta.main) {
	main(Bun.argv.slice(2)).catch((error: unknown) => {
		console.error(`moyeo_qa: ${safeError(error)}`);
		process.exitCode = 1;
	});
}
