import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import { runLocalSql } from "./local_database_support";
import { removeSyntheticUser } from "./privacy_cleanup_support";
import { clientOptions, createSyntheticUser, signInSyntheticUser } from "./privacy_test_support";

const city = z.object({
	city_id: z.string().uuid(), country_iso2: z.string(), name: z.string(), name_ascii: z.string(),
	entity_type: z.string(), timezone_scope: z.string(), default_currency: z.string(),
	timezone: z.string(), population: z.number(), latitude: z.number(), longitude: z.number(),
	next_after_population: z.number(), next_after_city_id: z.string().uuid(),
});
const page = z.object({
	rows: z.array(city.extend({ personal_visit_count: z.number() })).max(30),
	next: z.array(z.unknown()).nullable(),
});
const actor = crypto.randomUUID();
const other = crypto.randomUUID();
let admin: SupabaseClient;
let anonymous: SupabaseClient;
let client: SupabaseClient;
let secondClient: SupabaseClient;

function sql(query: string) {
	const result = runLocalSql(query);
	if (!result.succeeded) throw new TypeError("discovery_fixture_sql_failed");
	return result.output;
}

async function discover(params: Record<string, unknown>) {
	const response = await client.rpc("discover_destinations", params);
	expect(response.error).toBeNull();
	return page.parse(response.data);
}

describe("destination discovery", () => {
	beforeAll(async () => {
		const status = readLocalSupabaseStatus();
		admin = createClient(status.apiUrl.href, status.serviceRoleKey, clientOptions);
		anonymous = createClient(status.apiUrl.href, status.anonKey, clientOptions);
		client = createClient(status.apiUrl.href, status.anonKey, clientOptions);
		const user = await createSyntheticUser(admin, "discovery", actor);
		const second = await createSyntheticUser(admin, "other", other);
		secondClient = createClient(status.apiUrl.href, status.anonKey, clientOptions);
		await signInSyntheticUser(secondClient, second.credentials);
		await signInSyntheticUser(client, user.credentials);
		expect(sql(`select count(*) from public.trip_members where user_id='${actor}'`)).toBe("0");
	}, 60_000);

	afterAll(async () => {
		const cleaned = await Promise.all([actor, other].map(id => removeSyntheticUser(admin, id)));
		expect(cleaned).toEqual([true, true]);
	}, 60_000);

	it("curated-only: all 87 countries return the approved 239 live IDs in order", async () => {
		const catalog = z.array(z.object({
			iso: z.string(), live: z.string().uuid(), curated: z.string().uuid(),
		})).length(1023).parse(JSON.parse(sql(`select json_agg(json_build_object(
			'iso', country_iso2, 'live', city_id, 'curated', curated_destination_id))
			from public.curated_destination_catalog`)));
		const mapping = new Map(catalog.map(c => [c.live, c.curated]));
		const countries = [...new Set(catalog.map(c => c.iso))].sort();
		expect(countries).toHaveLength(87);
		const ordered: [string, string[]][] = [];
		for (const iso of countries) {
			const result = await discover({ p_country_iso2: iso });
			expect(result.next).toBeNull();
			expect(new Set(result.rows.map(row => row.country_iso2))).toEqual(new Set([iso]));
			expect(result.rows.length).toBeLessThanOrEqual(8);
			if (["JP", "KR", "CN", "US"].includes(iso)) expect(result.rows).toHaveLength(8);
			ordered.push([iso, result.rows.map(row => z.string().uuid().parse(mapping.get(row.city_id)))]);
		}
		expect(new Set(ordered.flatMap(([, ids]) => ids)).size).toBe(239);
		// Independent digest of [ISO, ordered CSV destination_id[]] from the approved editorial list.
		expect(new Bun.CryptoHasher("sha256").update(JSON.stringify(ordered)).digest("hex"))
			.toBe("d4f2fbab89d3a4ac50322af63b65dafac86c257af0473266a949b109e41000fc");
	});

	it("finds every non-featured live ID by its own Korean name", () => {
		const found = sql(`begin;
			set local request.jwt.claim.sub = '${actor}';
			select count(*) from public.curated_destination_catalog d
			left join private.featured_destinations f using (curated_destination_id)
			where f.rank is null and public.discover_destinations(d.country_iso2, d.name_ko)->'rows'
				@> jsonb_build_array(jsonb_build_object('city_id', d.city_id));
			rollback;`);
		expect(found).toBe("784");
	});

	it("uses the live city ID when an import reuses a GeoNames row", () => {
		const result = sql(`begin;
			set local request.jwt.claim.sub = '${actor}';
			with replacement as (
				insert into public.city_catalog(city_id,source,source_city_id,country_iso2,name,name_ascii,
					latitude,longitude,timezone,catalog_version)
				values (gen_random_uuid(),'geonames','${crypto.randomUUID()}','JP','Tokyo','Tokyo',
					35.68,139.69,'Asia/Tokyo','discovery-test') returning city_id
			)
			update public.curated_destination_catalog set city_id=(select city_id from replacement)
				where country_iso2='JP' and name_ko='도쿄';
			select city_id <> curated_destination_id
				and public.discover_destinations('JP') #>> '{rows,0,city_id}' = city_id::text
				and not exists (select from public.resolve_destination_ids(array[curated_destination_id]))
			from public.curated_destination_catalog where country_iso2='JP' and name_ko='도쿄';
			rollback;`);
		expect(result).toBe("t");
	});

	it("keeps small destinations searchable and resolves live IDs without personal data", async () => {
		const jp = await discover({ p_country_iso2: " jp ", p_query: "   " });
		expect(jp.rows[0]).toMatchObject({ name: "도쿄", default_currency: "JPY", timezone_scope: "locality" });
		expect(jp.rows.map(c => c.name)).not.toContain("유후인");
		const small = await discover({ p_query: "유 후인" });
		expect(small.rows.map(c => c.name)).toEqual(["유후인"]);
		const kr = await discover({ p_country_iso2: "KR" });
		expect(kr.rows.map(c => c.name)).not.toContain("고성군");
		const twins = await discover({ p_country_iso2: "KR", p_query: "고성군" });
		expect(new Set(twins.rows.map(c => c.name_ascii)).size).toBe(2);
		const ids = [...small.rows, ...twins.rows].map(c => c.city_id);
		const resolved = await client.rpc("resolve_destination_ids", {
			p_city_ids: [...ids, ...Array.from({length: 97}, () => crypto.randomUUID())],
		});
		expect(resolved.error).toBeNull();
		expect(z.array(city).parse(resolved.data).map(c => c.city_id)).toEqual(ids);
		for (const row of z.array(z.record(z.string(), z.unknown())).parse(resolved.data)) {
			expect(row).not.toHaveProperty("personal_visit_count");
		}
		expect((await discover({ p_query: "바하우" })).rows[0])
			.toMatchObject({ entity_type: "region", timezone_scope: "representative_point" });
	});

	it("orders exact, prefix and substring matches before editorial tie breaks", () => {
		const result = sql(`begin;
			set local request.jwt.claim.sub = '${actor}';
			insert into public.city_aliases(city_id, language_code, alias, normalized_alias)
				select d.city_id, 'en', a.term, a.term
				from (values ('도쿄','xqa16'),('유후인','qa16'),('오사카','qa16x'),('교토','qa16y'))
					a(label,term) join public.curated_destination_catalog d on d.name_ko=a.label
				where d.country_iso2='JP';
			select public.discover_destinations('JP', 'qa16');
			rollback;`);
		expect(page.parse(JSON.parse(result)).rows.map(c => c.name)).toEqual(["유후인", "오사카", "교토", "도쿄"]);
	});

	it("all pages of a equal the independent catalog plus alias SQL set", async () => {
		const expected = sql(`select d.city_id from public.curated_destination_catalog d
			where lower(normalize(d.name_ko || d.name_ascii, NFKC)) like '%a%'
			or exists (select from public.city_aliases a where a.city_id=d.city_id
				and lower(normalize(a.normalized_alias, NFKC)) like '%a%') order by d.city_id`).split("\n");
		const ids: string[] = [];
		let cursor: unknown[] | null = null;
		do {
			const result = await discover({ p_query: " Ａ ", p_cursor: cursor });
			ids.push(...result.rows.map(row => row.city_id));
			cursor = result.next;
			if (cursor) expect(result.rows).toHaveLength(30);
			expect(ids.length).toBeLessThanOrEqual(expected.length);
		} while (cursor);
		expect(ids.sort()).toEqual(expected);
	});

	it("wrong-cursor: rejects scope, altered rank, blank global search and invalid bounds", async () => {
		const { next } = await discover({ p_query: "a" });
		if (!next) throw new TypeError("missing_search_cursor");
		for (const params of [
			{ p_query: "b", p_cursor: next }, { p_query: "a", p_country_iso2: "KR", p_cursor: next },
			{ p_query: "a", p_cursor: [...next.slice(0, 2), 9, ...next.slice(3)] },
			{ p_country_iso2: "JP", p_cursor: next }, { p_query: "a", p_cursor: {} },
			{ p_query: " " }, { p_country_iso2: "K_" }, { p_query: "x".repeat(101) },
			...[null, 0, 31].map(p_limit => ({ p_query: "a", p_limit })),
		]) {
			expect((await client.rpc("discover_destinations", params)).status).toBe(400);
		}
		for (const p_query of ["%", "_"]) expect((await discover({ p_query })).rows).toEqual([]);
		for (const p_city_ids of [[], [null], Array(101).fill(actor)]) {
			expect((await client.rpc("resolve_destination_ids", { p_city_ids })).status).toBe(400);
		}
	});

	for (const rpc of ["discover_destinations", "resolve_destination_ids"]) {
		it(`${rpc}: effective definer cannot bypass RLS or inherit broader privileges`, () => {
			const owner = z.string().regex(/^[a-z0-9_]+$/).parse(sql(`select pg_get_userbyid(proowner)
				from pg_proc where pronamespace='public'::regnamespace and proname='${rpc}' and prosecdef`));
			const probe = sql(`begin;
				set local role ${owner};
				select current_user, rolbypassrls, rolsuper, rolcanlogin, rolinherit,
					row_security_active('public.personal_visit_journeys'),
					row_security_active('public.personal_visit_destinations'),
					row_security_active('public.personal_quick_city_visits'),
					row_security_active('public.city_catalog'),
					row_security_active('public.curated_destination_catalog'),
					row_security_active('public.city_aliases'),
					row_security_active('private.featured_destinations'),
					has_schema_privilege('public','create'),
					has_column_privilege('public.personal_visit_journeys','id','select'),
					has_column_privilege('public.personal_visit_journeys','title','select'),
					has_table_privilege('public.personal_quick_city_visits','update')
				from pg_roles where rolname=current_user;
				rollback;`);
			console.info("effective-role", rpc, probe);
			const visitAccess = rpc === "discover_destinations" ? "t" : "f";
			expect(probe).toBe(`${owner}|f|f|f|f|t|t|t|t|t|t|t|f|${visitAccess}|f|f`);
			expect(sql(`select 'security_invoker=true'=any(reloptions)
				from pg_class where oid='private.destination_metadata'::regclass`)).toBe("t");
		});
	}

	it("denies anonymous and service access to both RPCs", async () => {
		for (const caller of [anonymous, admin]) {
			expect([401, 403]).toContain((await caller.rpc("discover_destinations", { p_country_iso2: "JP" })).status);
			expect([401, 403]).toContain((await caller.rpc("resolve_destination_ids", { p_city_ids: [actor] })).status);
		}
	});

	for (const count of [30, 31, 60]) {
		it(`wrong-cursor: ${count} matches with duplicate aliases have no empty tail`, async () => {
			const key = crypto.randomUUID();
			const expected = sql(`with selected as (
					select city_id from public.curated_destination_catalog order by city_id limit ${count}
				), added as (
					insert into public.city_aliases(city_id, language_code, alias, normalized_alias)
					select city_id, lang, '${key}', '${key}' from selected cross join unnest(array['en','ko']) lang
					returning city_id
				) select distinct city_id from added order by city_id`).split("\n");
			try {
				expect(expected).toHaveLength(count);
				const first = await discover({ p_query: key });
				expect(first.rows).toHaveLength(30);
				expect(first.next === null).toBe(count === 30);
				const tail = first.next ? await discover({ p_query: key, p_cursor: first.next }) : null;
				expect(tail?.next ?? null).toBeNull();
				expect([...first.rows, ...tail?.rows ?? []].map(c => c.city_id).sort()).toEqual(expected);
			} finally {
				sql(`delete from public.city_aliases where normalized_alias='${key}'`);
			}
		});
	}

	it("does not substitute the country catalog when its featured ID is inactive", () => {
		const output = sql(`begin;
			update private.featured_destinations set curated_destination_id=gen_random_uuid() where iso2='AL';
			set local role authenticated;
			set local request.jwt.claim.sub = '${actor}';
			select public.discover_destinations('AL');
			rollback;`);
		expect(page.parse(JSON.parse(output))).toEqual({ rows: [], next: null });
	});

	it("counts only the caller's distinct visited journeys plus legacy quick visits", async () => {
		const tokyo = city.parse((await discover({ p_query: "Tokyo" })).rows[0]);
		sql(`begin;
			insert into public.personal_quick_city_visits(owner_id, city_id, undated_visit_count)
				values ('${actor}', '${tokyo.city_id}', 3), ('${other}', '${tokyo.city_id}', 8);
			with journeys as (
				insert into public.personal_visit_journeys(owner_id,date_precision,idempotency_key)
				values ('${actor}','unknown','visited'), ('${actor}','unknown','transit'), ('${other}','unknown','visited')
				returning id,idempotency_key
			) insert into public.personal_visit_destinations(journey_id,country_iso2,city_id_snapshot,visit_kind)
				select id,'JP','${tokyo.city_id}',idempotency_key from journeys cross join generate_series(1,2);
			commit;`);
		const result = await discover({ p_country_iso2: "JP" });
		expect(result.rows[0]).toMatchObject({ city_id: tokyo.city_id, personal_visit_count: 4 });
		const second = await secondClient.rpc("discover_destinations", { p_country_iso2: "JP" });
		expect(second.error).toBeNull();
		expect(page.parse(second.data).rows[0]).toMatchObject({ city_id: tokyo.city_id, personal_visit_count: 9 });
		// No owner predicate here: the role's policies alone must isolate both callers.
		for (const [id, expected] of [[actor, "2|2|3"], [other, "1|2|8"]] as const) {
			expect(sql(`begin;
				set local role destination_search_20261221;
				set local request.jwt.claim.sub = '${id}';
				select (select count(id) from public.personal_visit_journeys),
					(select count(journey_id) from public.personal_visit_destinations),
					(select sum(undated_visit_count) from public.personal_quick_city_visits);
				rollback;`)).toBe(expected);
		}
		for (const signed of [client, secondClient]) {
			const resolved = await signed.rpc("resolve_destination_ids", { p_city_ids: [actor, other, tokyo.city_id] });
			expect(resolved.error).toBeNull();
			expect(z.array(city.extend({
				admin1_code: z.string().nullable(), admin1_name: z.string().nullable(),
			}).strict()).parse(resolved.data).map(c => c.city_id)).toEqual([tokyo.city_id]);
		}
	});
});
