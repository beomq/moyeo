import { afterAll, beforeAll, expect, it } from "bun:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { GlobalTripFixture, runLocalSql } from "./global_trip_test_support";

const fixture = new GlobalTripFixture();
const uuid = z.string().uuid();
const share = "list_my_visit_share_destinations";
const city = z.object({
	city_id: uuid, next_after_city_id: uuid, next_after_population: z.number(),
});
const snapshot = z.object({
	id: uuid, journey_id: uuid, country_iso2: z.literal("JP"), city_id_snapshot: uuid,
	city_name: z.string().min(1), latitude: z.number(), longitude: z.number(),
	visit_kind: z.literal("visited"),
});

function sql(query: string) {
	const result = runLocalSql(query);
	if (!result.succeeded) throw new TypeError("visit_share_fixture_sql_failed");
	return result.output;
}

async function call(client: SupabaseClient, name: string, args: Record<string, unknown> = {}): Promise<unknown> {
	const result = await client.rpc(name, args);
	expect(result.error).toBeNull();
	return result.data;
}

beforeAll(async () => { await fixture.initialize(); }, 60_000);
afterAll(async () => { expect(await fixture.cleanup()).toBe(0); }, 60_000);

for (const name of ["browse_curated_destinations", "browse_destination_cities"]) {
	it(`${name}: literal percent, underscore and backslash match only the actual alias`, async () => {
		const { owner } = fixture.ready();
		const alias = "z".repeat(97) + "%_\\";
		const id = uuid.parse(sql(`insert into public.city_aliases(city_id,alias,normalized_alias)
			select city_id,'${alias}','${alias}' from public.curated_destination_catalog
			where country_iso2='JP' and name_ko='도쿄' returning city_id`));
		try {
			const matches: string[][] = [];
			for (const p_query of ["%", "_", "\\", "%_\\", alias]) {
				const rows = z.array(city).parse(await call(owner.client, name, { p_country_iso2: "JP", p_query }));
				matches.push(rows.map(row => row.city_id));
			}
			expect(matches.map(ids => ids.length)).toEqual([1, 1, 1, 1, 1]);
			expect(matches.flat()).toEqual([id, id, id, id, id]);
		} finally {
			sql(`delete from public.city_aliases where city_id='${id}' and normalized_alias='${alias}'`);
		}
	});

	it(`${name}: normal alias pages retain population and UUID order and input limits`, async () => {
		const { owner } = fixture.ready();
		const args = { p_country_iso2: "JP", p_query: " A ", p_limit: 2 };
		const expected = sql(`select c.city_id from public.curated_destination_catalog k
			join public.city_catalog c using(city_id) where k.country_iso2='JP'
			and exists(select from public.city_aliases a where a.city_id=c.city_id and strpos(a.normalized_alias,'a')>0)
			order by c.population desc,c.city_id limit 4`).split("\n");
		const first = z.array(city).length(2).parse(await call(owner.client, name, args));
		const tail = city.parse(first.at(-1));
		const next = z.array(city).length(2).parse(await call(owner.client, name, {
			...args, p_after_city_id: tail.next_after_city_id, p_after_population: tail.next_after_population,
		}));
		expect([...first, ...next].map(row => row.city_id)).toEqual(expected);
		for (const invalid of [{ p_query: "x".repeat(101) }, { p_query: " " }, { p_after_population: 1 },
			{ p_after_city_id: tail.city_id }, { p_limit: 51 }]) {
			expect((await owner.client.rpc(name, { ...args, ...invalid })).status).toBe(400);
		}
	});
}

it("seven legacy visits cannot qualify a detached undated future Tokyo stop for sharing", async () => {
	const { owner: { client }, admin } = fixture.ready();
	const tokyo = uuid.parse(sql(`select city_id from public.curated_destination_catalog
		where country_iso2='JP' and name_ko='도쿄'`));
	await call(client, "set_my_quick_city_visit_count", {
		p_city_id: tokyo, p_undated_visit_count: 7, p_idempotency_key: crypto.randomUUID(),
	});
	const trip = uuid.parse(await call(client, "create_trip_with_owner", {
		p_title: "pending", p_start_date: "2099-01-01", p_end_date: "2099-01-31",
		p_base_currency: "KRW", p_description: "", p_gphotos_album_url: "",
	}));
	let identity: string | undefined;
	let journey: string;
	try {
		identity = uuid.parse(await call(client, "confirm_destination_identity", {
			p_trip_id: trip, p_city_id: tokyo, p_country_iso2: "JP", p_provider_place_id: null,
			p_raw_label: "도쿄", p_manual_timezone: null, p_resolution_source: "catalog",
		}));
		const stop = z.object({ id: uuid }).parse(await call(client, "upsert_trip_stop", {
			p_stop_id: null, p_trip_id: trip, p_destination_id: identity, p_position: 100,
			p_local_start_date: null, p_local_end_date: null, p_timezone: "Asia/Tokyo", p_visit_kind: "visit",
		}));
		await call(client, "set_my_stop_attendance", {
			p_stop_id: stop.id, p_status: "attending", p_join_local_date: null, p_join_local_time: null,
			p_leave_local_date: null, p_leave_local_time: null, p_timezone: null,
		});
		journey = uuid.parse(await call(client, "import_confirmed_trip_visit", {
			p_trip_id: trip, p_stop_ids: [stop.id], p_idempotency_key: crypto.randomUUID(),
		}));
	} finally {
		expect((await admin.from("trips").delete().eq("id", trip)).error).toBeNull();
		if (identity) expect((await admin.from("destination_identities").delete().eq("id", identity)).error).toBeNull();
	}
	expect(await call(client, "get_my_visit_summary")).toMatchObject({
		journeyCount: 0, countries: [{ countryIso2: "JP", visitCount: 1 }],
		cities: [{ cityId: tokyo, visitCount: 7 }],
	});
	expect(await call(client, "my_visit_country_page", { p_iso2: "JP" })).toEqual({ rows: [], next: null });
	const raw = z.array(snapshot).length(1).parse(await call(client, "list_my_visit_destinations"));
	expect(raw[0]).toMatchObject({ journey_id: journey, city_id_snapshot: tokyo });
	expect(await call(client, share)).toEqual([]);
	expect(await call(client, "delete_my_visit", { p_journey_id: journey })).toBe(true);
	expect(await call(client, "list_my_visit_destinations")).toEqual([]);
	expect(await call(client, share)).toEqual([]);
});

it("share pages only complete past snapshots, retry and account switch at 1000+1", async () => {
	const { editor, viewer } = fixture.ready();
	const journey = uuid.parse(sql(`insert into public.personal_visit_journeys(owner_id,date_precision,idempotency_key)
		values ('${editor.id}','unknown','pages') returning id`));
	const ids = sql(`with added as (
		insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind,
			city_id_snapshot,city_name,latitude,longitude,local_start_date,local_end_date)
		select '${journey}','JP','visited',city_id,'Osaka',34,135,'2020-01-01','2020-01-01'
		from public.curated_destination_catalog cross join generate_series(1,1001)
		where country_iso2='JP' and name_ko='오사카' returning id
	) select id from added order by id`).split("\n");
	expect(ids).toHaveLength(1001);
	sql(`insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind,
			city_id_snapshot,city_name,latitude,longitude,local_start_date,local_end_date)
		select '${journey}','JP',kind,case when has_id then city_id end,label,lat,lon,day,day
		from public.curated_destination_catalog cross join (values
			('visited',true,'pending',35,139,date '2099-01-01'),
			('transit',true,'transfer',35,139,null),
			('visited',true,'missing',null,null,null),
			('visited',true,'  ',35,139,null),
			('visited',false,'manual',35,139,null)
		) cases(kind,has_id,label,lat,lon,day) where country_iso2='JP' and name_ko='도쿄'`);
	const rows = z.array(snapshot.strict());
	const first = rows.parse(await call(editor.client, share));
	expect(first.map(row => row.id)).toEqual(ids.slice(0, 1000));
	const cursor = { p_after_id: first.at(-1)?.id, p_limit: 1000 };
	const tail = rows.parse(await call(editor.client, share, cursor));
	expect(tail.map(row => row.id)).toEqual(ids.slice(1000));
	expect(await call(viewer.client, share, cursor)).toEqual([]);
	expect(await call(viewer.client, share)).toEqual([]);
	expect(await call(editor.client, share, cursor)).toEqual(tail);
	expect(await call(editor.client, "delete_my_visit", { p_journey_id: journey })).toBe(true);
	expect(await call(editor.client, share, cursor)).toEqual([]);
});

it("share uses active caller RLS and rejects missing identity, forbidden roles and invalid pages", async () => {
	const { owner, anonymous, admin } = fixture.ready();
	expect(sql(`begin; set local role authenticated;
		select prosecdef,proconfig,row_security_active('public.personal_visit_journeys'),
			row_security_active('public.personal_visit_destinations'),
			has_function_privilege('anon',oid,'execute'),has_function_privilege('service_role',oid,'execute')
		from pg_proc where oid='public.${share}(uuid,integer)'::regprocedure; rollback;`))
		.toBe("f|{search_path=pg_catalog}|t|t|f|f");
	expect(runLocalSql(`begin; set local role authenticated; select * from public.${share}(); rollback;`).succeeded)
		.toBe(false);
	for (const caller of [anonymous, admin]) {
		expect([401, 403]).toContain((await caller.rpc(share, {})).status);
	}
	for (const args of [{ p_after_id: "bad" }, ...[null, 0, 1001].map(p_limit => ({ p_limit }))]) {
		expect((await owner.client.rpc(share, args)).status).toBe(400);
	}
});
