import { describe, expect, it, onTestFinished } from "bun:test";
import {
	existsSync, lstatSync, mkdtempSync, readdirSync, readFileSync, rmSync, symlinkSync, writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { z } from "zod";
import {
	stageQaWorkspace,
	withOwnedStack,
} from "../../scripts/moyeo_qa";
import { itineraryCatalogIntact } from "../../scripts/moyeo_qa_catalog";
import { runLocalSql } from "./local_database_support";
import {
	LOCAL_SUPABASE_WORKDIR_ENV,
	parseLocalSupabaseStatus,
	readLocalSupabaseStatus,
} from "./local_supabase_status";

async function workspace(lane = "01") {
	const owner = await stageQaWorkspace(lane);
	onTestFinished(() => {
		rmSync(owner.workdir, { recursive: true, force: true });
		rmSync(`${owner.workdir}.owner`, { force: true });
	});
	return owner;
}

type Workspace = Awaited<ReturnType<typeof workspace>>;

function endpoints(owner: Workspace) {
	return {
		API_URL: `http://127.0.0.1:${owner.apiPort}`,
		DB_URL: `postgresql://postgres:synthetic@127.0.0.1:${owner.dbPort}/postgres`,
		ANON_KEY: "synthetic-anon",
		SERVICE_ROLE_KEY: "synthetic-service",
	};
}

function cli(command: string, workdir: string) {
	return Bun.spawnSync([process.execPath, "--no-env-file", "./supabase/scripts/moyeo_qa.ts", command], {
		env: { ...process.env, [LOCAL_SUPABASE_WORKDIR_ENV]: workdir },
		stdin: "ignore",
		stdout: "pipe",
		stderr: "pipe",
		timeout: 10_000,
	});
}

describe("owned-fixture", () => {
	it("stages independent local projects without copying linked project state", async () => {
		const first = await workspace();
		const second = await workspace();
		expect(first.projectId).not.toBe(second.projectId);
		expect(first.workdir).toMatch(/^\/tmp\/moyeo-qa-[a-z0-9]+-01-[a-zA-Z0-9]+$/);
		const root = join(first.workdir, "supabase");
		const config = z.object({
			project_id: z.string(),
			api: z.object({ port: z.number() }),
			db: z.object({ port: z.number(), shadow_port: z.number() }),
		}).parse(Bun.TOML.parse(readFileSync(join(root, "config.toml"), "utf8")));
		expect(config.project_id).toBe(first.projectId);
		if (Bun.env.SUPABASE_EXPERIMENTAL_STACK_ENABLED === "1") {
			const local = Bun.TOML.parse(readFileSync(join(root, "config.toml"), "utf8"));
			expect(local).toMatchObject({ local_smtp: { enabled: false } });
			expect(local).not.toHaveProperty("inbucket");
		}
		const ports = [config.api.port, config.db.port, config.db.shadow_port];
		expect(new Set(ports).size).toBe(3);
		expect(ports).toEqual([first.apiPort, first.dbPort, first.shadowPort]);
		expect(ports.some((port) => [26321, 26322].includes(port))).toBe(false);
		expect(existsSync(join(root, ".temp"))).toBe(false);
		for (const file of ["migrations/202609120002_curated_global_search.sql", "functions/accept-invite/index.ts"]) {
			expect(readFileSync(join(root, file))).toEqual(readFileSync(join("supabase", file)));
		}
	});

	it("allows a request to the exact API listener bound to this owner", async () => {
		const owner = await workspace();
		const server = Bun.serve({
			hostname: "127.0.0.1", port: owner.apiPort,
			fetch: () => new Response(null, { status: 204 }),
		});
		try {
			const result = await withOwnedStack(owner.workdir,
				() => parseLocalSupabaseStatus(JSON.stringify(endpoints(owner))),
				({ apiUrl }) => fetch(apiUrl, { redirect: "error", signal: AbortSignal.timeout(2_000) }),
			);
			expect(result.status).toBe(204);
		} finally {
			server.stop(true);
		}
	});

	// Linux takes the port of an outgoing connection from 32768 on, macOS from 49152 on.
	it("keeps the simulator's ports where no outgoing connection can take them", async () => {
		const owner = await workspace("native");
		expect(Math.max(owner.apiPort, owner.dbPort)).toBeLessThan(32768);
	});

	it("refuses native setup if the dedicated DB port is already occupied", async () => {
		let listener;
		try {
			listener = Bun.serve({ hostname: "127.0.0.1", port: 26322, fetch: () => new Response() });
		} catch (error) {
			if (!(error instanceof Error && "code" in error && error.code === "EADDRINUSE")) throw error;
		}
		try {
			await expect(workspace("native")).rejects.toThrow("port_unavailable");
		} finally {
			listener?.stop(true);
		}
	});

	it.each([["01", 3], ["native", 1]] as const)("starts lane %s at most %i times and keeps nothing", (lane, attempts) => {
		const bin = mkdtempSync(join(tmpdir(), "moyeo-qa-bin-"));
		onTestFinished(() => rmSync(bin, { recursive: true, force: true }));
		// The stand-in CLI refuses every start, as when a named port was taken in between.
		writeFileSync(join(bin, "supabase"), `#!/bin/bash
[ "$1" = start ] || { echo '{"stacks":[]}'; exit; }
while [ "$1" != --workdir ]; do shift; done
echo $(sed -n 's/^.*port = //p' "$2/supabase/config.toml") >> "${bin}/starts"
exit 1
`, { mode: 0o755 });
		for (const name of ["psql", "pg_dump", "pg_restore"]) writeFileSync(join(bin, name), "#!/bin/bash\n", { mode: 0o755 });
		const workspaces = () => readdirSync("/tmp").filter((name) => name.startsWith("moyeo-qa-")).sort();
		const before = workspaces();
		const run = Bun.spawnSync([process.execPath, "--no-env-file", "./supabase/scripts/moyeo_qa.ts", "prepare", "--lane", lane], {
			env: { PATH: `${bin}:${process.env.PATH}`, HOME: process.env.HOME, SUPABASE_EXPERIMENTAL_STACK_ENABLED: "1" },
			stdin: "ignore", stdout: "pipe", stderr: "pipe", timeout: 20_000,
		});
		expect(run.exitCode).toBe(1);
		expect(run.stderr.toString().trim().split("\n").at(-1)).toBe("moyeo_qa: stack_start");
		const starts = readFileSync(join(bin, "starts"), "utf8").trim().split("\n");
		expect(starts.every((ports) => /^\d+ \d+ \d+$/.test(ports))).toBe(true);
		expect(starts).toHaveLength(attempts);
		expect(new Set(starts).size).toBe(attempts);
		expect(workspaces()).toEqual(before);
	});

	const prepared = Bun.env[LOCAL_SUPABASE_WORKDIR_ENV];
	if (prepared !== undefined) {
		it("retains legacy GeoNames live IDs and ASCII aliases alongside curated display names", () => {
			expect(cli("verify-owner", prepared).exitCode).toBe(0);
			const result = runLocalSql(`
				select c.source_city_id,c.country_iso2,c.name_ascii,d.name_ko,d.name_ascii
				from public.city_catalog c join public.curated_destination_catalog d using(city_id)
				where c.source='geonames' and c.city_id<>d.curated_destination_id
				order by c.source_city_id;
			`);
			expect(result).toEqual({ succeeded: true, output: [
				"2643743|GB|London|런던|London",
				"2657896|CH|Zurich|취리히|Zürich",
				"3173435|IT|Milano|밀라노|Milan",
			].join("\n") });
		});

		it("rejects a stale alias even when the curated row and source ID still exist", () => {
			expect(cli("verify-owner", prepared).exitCode).toBe(0);
			const result = runLocalSql(`
				begin;
				select ${itineraryCatalogIntact};
				update public.city_aliases a set normalized_alias='qa-stale'
				from public.city_catalog c where c.city_id=a.city_id and c.source='geonames'
					and c.source_city_id='2657896' and a.normalized_alias='zurich' and a.language_code='und';
				select ${itineraryCatalogIntact};
				rollback;
				select ${itineraryCatalogIntact};
			`);
			expect(result).toEqual({ succeeded: true, output: "t\nf\nt" });
		});

		it("verifies the prepared Supabase stack and reaches its Auth health endpoint", async () => {
			const result = cli("verify-owner", prepared);
			expect(result.exitCode).toBe(0);
			const health = await withOwnedStack(prepared, readLocalSupabaseStatus, ({ apiUrl }) =>
				fetch(new URL("/auth/v1/health", apiUrl), { redirect: "error", signal: AbortSignal.timeout(5_000) }),
			);
			expect(health.status).toBe(200);
		});

		it("persists the role, settlement, pagination and independent visit fixtures in the owned database", async () => {
			expect(cli("verify-owner", prepared).exitCode).toBe(0);
			const { databaseUrl } = withOwnedStack(prepared, readLocalSupabaseStatus, (stack) => stack);
			const fixture = join(prepared, "qa-fixture.json");
			for (const path of [fixture, join(prepared, "curated-before.dump")]) {
				const stat = lstatSync(path);
				expect(stat.isFile() && stat.size > 0 && (stat.mode & 0o777) === 0o600).toBe(true);
			}
			const { users, kabul } = z.object({
				users: z.record(z.string(), z.object({ id: z.uuid() })),
				kabul: z.object({ trip: z.uuid(), identity: z.uuid(), city: z.uuid(), stop: z.uuid() }),
			}).parse(JSON.parse(readFileSync(fixture, "utf8")));
			await using sql = new Bun.SQL(databaseUrl, { max: 1, connectionTimeout: 3 });
			const [actual] = await sql`
				with actors as (
					select key as actor, (value->>'id')::uuid as id from jsonb_each(${JSON.stringify(users)}::text::jsonb)
				), memberships as (
					select a.actor, m.role, m.trip_id from actors a
					left join public.trip_members m on a.id=m.user_id and m.status='accepted'
				), sizes as (
					select m.trip_id,count(e.id)::int as n from memberships m left join public.expenses e
					on e.trip_id=m.trip_id and e.visibility='trip' where m.actor='owner' group by m.trip_id
				), visits as (
					select a.actor, d.* from actors a join public.personal_visit_journeys j on a.id=j.owner_id
					join public.personal_visit_destinations d on d.journey_id=j.id where d.visit_kind='visited'
				)
				select
					(select count(*)::int from actors a join auth.users u on u.id=a.id) as accounts,
					(select count(*)::int from sizes) as trips,
					(select count(*)::int from memberships where actor='viewer' and role='viewer') as viewer,
					(select count(trip_id)::int from memberships where actor='outsider') as outsider,
					(select array_agg(distinct n order by n) from sizes) as sizes,
					(select array_agg(m.role::text order by m.role) from memberships m where m.trip_id=${kabul.trip}) as roles,
					(select count(*)::int from actors a join public.profiles p on p.id=a.id
						where a.actor in ('editor','viewer') and p.name='동명이인') as namesakes,
					(select count(distinct p.user_id)::int from public.expenses e join public.expense_participants p
						on p.expense_id=e.id where e.trip_id=${kabul.trip} and e.amount_base=30000 and p.amount=10000) as shares,
					(select count(*)::int from public.trip_stops s join public.destination_identities d on s.destination_id=d.id
						where s.id=${kabul.stop} and d.id=${kabul.identity} and d.city_id=${kabul.city}) as retained,
					(select count(*)::int from public.curated_destination_catalog) as destinations,
					(select count(distinct city_id_snapshot)::int from visits where actor='owner' and country_iso2='JP'
						and city_name in ('Tokyo','Yokohama','Kyoto','Osaka')) as japan,
					(select array_agg(country_iso2) from visits where actor='editor') as single_country,
					(select count(*)::int from visits where actor='viewer') as detailed,
					(select count(*)::int from public.personal_quick_city_visits where owner_id=(select id from actors where actor='viewer')) as legacy,
					(select count(*)::int from visits where actor='raw' and city_id_snapshot is null and city_name='직접 입력') as raw,
					(select count(distinct city_id_snapshot)::int from visits where actor='goseong' and city_name like 'Goseong-gun,%') as goseong,
					(select count(distinct city_id_snapshot)::int from visits where actor='many') as many`;
			const row = z.strictObject({
				accounts: z.int(), trips: z.int(), viewer: z.int(), outsider: z.int(),
				sizes: z.instanceof(Int32Array), roles: z.array(z.string()),
				namesakes: z.int(), shares: z.int(), retained: z.int(), destinations: z.int(),
				japan: z.int(), single_country: z.array(z.string()), detailed: z.int(), legacy: z.int(),
				raw: z.int(), goseong: z.int(), many: z.int(),
			}).parse(actual);
			expect({ ...row, sizes: Array.from(row.sizes) }).toEqual({
				accounts: 7, trips: 20, viewer: 1, outsider: 0, sizes: [0, 1, 999, 1000, 1001],
				roles: ["owner", "editor", "viewer"], namesakes: 2, shares: 3, retained: 1, destinations: 1023,
				japan: 4, single_country: ["SG"], detailed: 0, legacy: 1, raw: 1, goseong: 2, many: 1001,
			});
		});
	}
});

describe("foreign-workdir", () => {
	it.each(["", "1", "../01", "001", "01/native", "Native"])("rejects unsafe lane %j", async (lane) => {
		await expect(workspace(lane)).rejects.toThrow("invalid_lane");
	});

	it("refuses arbitrary, moved, linked and copied workdirs before consulting Supabase", async () => {
		const first = await workspace();
		const second = await workspace();
		const link = join(first.workdir, "alias");
		symlinkSync(second.workdir, link);
		const marker = ".moyeo-qa.json";
		writeFileSync(join(second.workdir, marker), readFileSync(join(first.workdir, marker)));
		let calls = 0;
		for (const path of [undefined, "", process.cwd(), "/tmp", link, `${first.workdir}/../${first.projectId}`, second.workdir]) {
			expect(() => withOwnedStack(path, () => {
				calls++;
				return parseLocalSupabaseStatus(JSON.stringify(endpoints(first)));
			}, () => calls++)).toThrow();
		}
		expect(calls).toBe(0);
	});

	it.each(["forged", "project", "port", "symlink", "unregistered"])(
		"refuses verify-owner and dispose without deleting a %s workspace", async (change) => {
			const owner = await workspace();
			const marker = join(owner.workdir, ".moyeo-qa.json");
			const config = join(owner.workdir, "supabase/config.toml");
			const content = readFileSync(config, "utf8");
			switch (change) {
				case "forged": writeFileSync(marker, '{"run":"arbitrary-secret"}'); break;
				case "project": writeFileSync(config, content.replace(owner.projectId, "unrelated")); break;
				case "port": writeFileSync(config, content.replace(String(owner.dbPort), "12345")); break;
				case "symlink": rmSync(marker); symlinkSync(`${owner.workdir}.owner`, marker); break;
				case "unregistered": rmSync(`${owner.workdir}.owner`); break;
			}
			for (const command of ["verify-owner", "dispose"]) {
				const result = cli(command, owner.workdir);
				expect(result.exitCode).toBe(1);
				expect(result.stdout.byteLength).toBe(0);
				expect(result.stderr.toString().trim()).toBe("moyeo_qa: foreign_workdir");
				expect(existsSync(config)).toBe(true);
			}
		},
	);

	it("blocks foreign hosts, routing overrides and mismatched ports before any DB or teardown action", async () => {
		const owner = await workspace();
		const valid = endpoints(owner);
		const wrong = [
			{ API_URL: "http://127.0.0.1.invalid" },
			{ API_URL: `http://127.0.0.1:${owner.dbPort}` },
			{ API_URL: `${valid.API_URL}/rest/v1` },
			{ DB_URL: undefined },
			{ DB_URL: valid.DB_URL.replace("127.0.0.1", "example.invalid") },
			{ DB_URL: valid.DB_URL.replace(`:${owner.dbPort}`, `:${owner.apiPort}`) },
			{ DB_URL: `${valid.DB_URL}?hostaddr=192.0.2.1` },
			{ DB_URL: `${valid.DB_URL}?service=other` },
			{ DB_URL: `${valid.DB_URL}#fragment` },
			{ DB_URL: valid.DB_URL.replace(/\/postgres$/, "/other") },
			{ DB_URL: valid.DB_URL.replace("postgresql:", "http:") },
		];
		let actions = 0;
		for (const fields of wrong) {
			const status = JSON.stringify({ ...valid, ...fields });
			expect(() => withOwnedStack(owner.workdir, () => parseLocalSupabaseStatus(status), () => actions++)).toThrow();
		}
		expect(actions).toBe(0);
	});
});
