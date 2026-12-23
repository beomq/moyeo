import { afterAll, beforeAll, expect, it } from "bun:test";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import { runLocalSql } from "./local_database_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import { removeSyntheticUser } from "./privacy_cleanup_support";
import { clientOptions, createSyntheticUser, signInSyntheticUser } from "./privacy_test_support";

const rpc = "my_visit_country_page";
const actor = crypto.randomUUID();
const other = crypto.randomUUID();
let admin: SupabaseClient;
let anonymous: SupabaseClient;
let client: SupabaseClient;
let second: SupabaseClient;
const uuid = z.string().uuid();
const group = z.object({
	journey_id: uuid,
	destinations: z.array(z.object({
		id: uuid, journey_id: uuid, country_iso2: z.literal("JP"),
		visit_kind: z.literal("visited"), city_name: z.string().nullable(),
		city_id_snapshot: uuid.nullable(),
	}).strict()).nonempty(),
}).strict();
const page = z.object({
	rows: z.array(group).max(30),
	next: uuid.nullable(),
}).strict();

function sql(query: string) {
	const result = runLocalSql(query);
	if (!result.succeeded) throw new TypeError("visit_fixture_sql_failed");
	return result.output;
}

async function readPage(caller: SupabaseClient, iso: string, after: string | null = null) {
	const response = await caller.rpc(rpc, {
		p_iso2: iso, p_after_journey_id: after, p_limit: 30,
	});
	expect(response.error).toBeNull();
	return page.parse(response.data);
}

beforeAll(async () => {
	const status = readLocalSupabaseStatus();
	admin = createClient(status.apiUrl.href, status.serviceRoleKey, clientOptions);
	anonymous = createClient(status.apiUrl.href, status.anonKey, clientOptions);
	client = createClient(status.apiUrl.href, status.anonKey, clientOptions);
	second = createClient(status.apiUrl.href, status.anonKey, clientOptions);
	const user = await createSyntheticUser(admin, "visit-page", actor);
	const peer = await createSyntheticUser(admin, "visit-peer", other);
	await signInSyntheticUser(client, user.credentials);
	await signInSyntheticUser(second, peer.credentials);
	sql(`begin;
		insert into public.personal_visit_journeys(owner_id,date_precision,idempotency_key)
			select '${actor}', 'unknown', n::text from generate_series(1,1001) n;
		insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind)
			select id,'JP','visited' from public.personal_visit_journeys where owner_id='${actor}';
		insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind,city_name,city_id_snapshot)
			select j.id,'JP','visited',c.name_ko,c.city_id from public.personal_visit_journeys j
			cross join public.curated_destination_catalog c cross join generate_series(1,2)
			where j.owner_id='${actor}' and j.idempotency_key='1'
				and c.country_iso2='JP' and c.name_ko in ('도쿄','오사카');
		insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind,city_name)
			select j.id,d.* from public.personal_visit_journeys j cross join
				(values ('JP','visited','직접 입력'),('JP','transit','경유'),('FR','transit','Paris'),
					('IT','visited','Milano')) d
			where j.owner_id='${actor}' and j.idempotency_key='1';
		insert into public.personal_quick_city_visits(owner_id,city_id,undated_visit_count)
			select '${actor}',city_id,7 from public.curated_destination_catalog
			where country_iso2='KR' order by city_id limit 1;
		with peer as (
			insert into public.personal_visit_journeys(owner_id,date_precision,idempotency_key)
			values ('${other}','unknown','peer') returning id
		) insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind,city_name)
			select id,'JP','visited','peer' from peer;
		commit;`);
}, 60_000);

afterAll(async () => {
	const cleaned = await Promise.all([actor, other].map(id => removeSyntheticUser(admin, id)));
	expect(cleaned).toEqual([true, true]);
}, 60_000);

it("visited-only: 1001 journeys, complete same-country groups, selectable tail", async () => {
	const ids = sql(`select id from public.personal_visit_journeys
		where owner_id='${actor}' order by id`).split("\n");
	expect(ids).toHaveLength(1001);
	const groups: z.infer<typeof group>[] = [];
	let cursor: string | null = null;
	for (let n = 0; n < 34; n++) {
		const result = await readPage(client, "JP", cursor);
		expect(result.rows).toHaveLength(n === 33 ? 11 : 30);
		expect(result.next).toBe(n === 33 ? null : ids[30 * n + 29]);
		groups.push(...result.rows);
		cursor = result.next;
	}
	expect(groups.map(row => row.journey_id)).toEqual(ids);
	expect(groups.every(row => row.destinations.every(d => d.journey_id === row.journey_id))).toBe(true);
	const multiple = groups.filter(row => row.destinations.length > 1);
	expect(multiple).toHaveLength(1);
	expect(multiple[0]?.destinations.map(d => d.city_name).sort())
		.toEqual([null, "도쿄", "도쿄", "오사카", "오사카", "직접 입력"].sort());
	const lastId = uuid.parse(ids.at(-1));
	const tail = await client.from("personal_visit_journeys").select("id").eq("id", lastId).single();
	expect(tail.error).toBeNull();
	expect(tail.data).toEqual({ id: lastId });
	const hidden = await second.from("personal_visit_journeys").select("id").eq("id", lastId);
	expect(hidden.error).toBeNull();
	expect(hidden.data).toEqual([]);
});

it("visited-only: one journey per country and city, legacy counts stay undated", async () => {
	const summary = await client.rpc("get_my_visit_summary");
	expect(summary.error).toBeNull();
	expect(summary.data).toMatchObject({
		journeyCount: 1001,
		countries: [
			{ countryIso2: "IT", detailedJourneyCount: 1 },
			{ countryIso2: "JP", detailedJourneyCount: 1001 },
			{ countryIso2: "KR", detailedJourneyCount: 0, hasLegacyQuickVisits: true },
		],
		cities: [
			{ countryIso2: "JP", visitCount: 1 }, { countryIso2: "JP", visitCount: 1 },
			{ countryIso2: "KR", visitCount: 7 },
		],
	});
});

it("no-phantom: transit, legacy-only, unknown and other account", async () => {
	for (const iso of ["FR", "KR", "ZZ"]) {
		expect(await readPage(client, iso)).toEqual({ rows: [], next: null });
	}
	const peer = await readPage(second, "JP");
	expect(peer.rows).toHaveLength(1);
	expect(peer.rows[0]?.destinations.map(d => d.city_name)).toEqual(["peer"]);
});

it("no-phantom: invoker, active RLS, no anonymous or service access", async () => {
	expect(sql(`begin; set local role authenticated;
		select prosecdef, proconfig, row_security_active('public.personal_visit_journeys'),
			row_security_active('public.personal_visit_destinations'),
			has_function_privilege('anon',oid,'execute'),
			has_function_privilege('service_role',oid,'execute')
		from pg_proc where oid='public.my_visit_country_page(text,uuid,integer)'::regprocedure;
		rollback;`)).toBe("f|{search_path=pg_catalog}|t|t|f|f");
	expect(runLocalSql(`begin; set local role authenticated;
		select public.my_visit_country_page('JP'); rollback;`).succeeded).toBe(false);
	for (const caller of [anonymous, admin]) {
		expect([401, 403]).toContain((await caller.rpc(rpc, { p_iso2: "JP" })).status);
	}
});

it("no-phantom: invalid ISO, cursor and page sizes fail closed", async () => {
	for (const args of [
		{ p_iso2: null }, { p_iso2: "J%" }, { p_iso2: "JPN" },
		{ p_after_journey_id: "bad" }, ...[null, 0, 31].map(p_limit => ({ p_limit })),
	]) {
		expect((await client.rpc(rpc, { p_iso2: "JP", ...args })).status).toBe(400);
	}
});

async function call(caller: SupabaseClient, name: string, args: Record<string, unknown> = {}): Promise<unknown> {
	const response = await caller.rpc(name, args);
	expect(response.error).toBeNull();
	return response.data;
}

async function projection(caller: SupabaseClient, iso: string) {
	const summary = z.object({
		journeyCount: z.number(),
		countries: z.array(z.object({ countryIso2: z.string() })),
		cities: z.array(z.object({ countryIso2: z.string() })),
	}).parse(await call(caller, "get_my_visit_summary"));
	const detail = z.object({ rows: z.array(z.unknown()) })
		.parse(await call(caller, rpc, { p_iso2: iso }));
	return [summary.journeyCount, summary.countries.map(c => c.countryIso2),
		summary.cities.map(c => c.countryIso2), detail.rows.length];
}

for (const [start, end] of [["2099-01-10", "2099-01-11"], [null, null]] as const) {
it(`no-phantom: authenticated 2099 Lima import (${start ?? "undated"}) stays stored, not visited, even after source deletion`, async () => {
	const before = [1, ["JP"], [], 0];
	const trip = uuid.parse(await call(second, "create_trip_with_owner", {
		p_title: "future visit", p_start_date: "2099-01-01", p_end_date: "2099-01-31",
		p_base_currency: "KRW", p_description: "", p_gphotos_album_url: "",
	}));
	let identity: string | undefined;
	let journey: string | undefined;
	let imported: unknown;
	try {
		identity = uuid.parse(await call(second, "confirm_destination_identity", {
			p_trip_id: trip, p_city_id: null, p_country_iso2: "PE", p_provider_place_id: null,
			p_raw_label: "Lima", p_manual_timezone: "America/Lima", p_resolution_source: "manual",
		}));
		const stop = z.object({ id: uuid }).parse(await call(second, "upsert_trip_stop", {
			p_stop_id: null, p_trip_id: trip, p_destination_id: identity, p_position: 100,
			p_local_start_date: start, p_local_end_date: end,
			p_timezone: "America/Lima", p_visit_kind: "visit",
		}));
		await call(second, "set_my_stop_attendance", {
			p_stop_id: stop.id, p_status: "attending", p_join_local_date: null, p_join_local_time: null,
			p_leave_local_date: null, p_leave_local_time: null, p_timezone: null,
		});
		expect(await projection(second, "PE")).toEqual(before);
		journey = uuid.parse(await call(second, "import_confirmed_trip_visit", {
			p_trip_id: trip, p_stop_ids: [stop.id], p_idempotency_key: crypto.randomUUID(),
		}));
		const stored = await second.from("personal_visit_destinations")
			.select("visit_kind,local_start_date,local_end_date").eq("journey_id", journey);
		expect(stored.error).toBeNull();
		expect(stored.data).toEqual([{
			visit_kind: "visited", local_start_date: start, local_end_date: end,
		}]);
		expect(await call(client, "delete_my_visit", { p_journey_id: journey })).toBe(false);
		expect(await call(client, rpc, { p_iso2: "PE" })).toEqual({ rows: [], next: null });
		imported = await projection(second, "PE");
	} finally {
		const removed = await admin.from("trips").delete().eq("id", trip);
		expect(removed.error).toBeNull();
		if (identity) expect((await admin.from("destination_identities").delete().eq("id", identity)).error).toBeNull();
	}
	const preserved = await second.from("personal_visit_journeys")
		.select("source_trip_id,date_precision,start_date,end_date").eq("id", journey).single();
	expect(preserved.error).toBeNull();
	expect(preserved.data).toEqual({
		source_trip_id: null, date_precision: start ? "day" : "unknown", start_date: start, end_date: end,
	});
	const detached = await projection(second, "PE");
	expect(await call(second, "delete_my_visit", { p_journey_id: journey })).toBe(true);
	expect(await projection(second, "PE")).toEqual(before);
	expect([imported, detached]).toEqual([before, before]);
});
}

it("no-phantom: transit-only journey never increases the total", async () => {
	const before = await projection(second, "FR");
	const id = uuid.parse(sql(`with added as (
		insert into public.personal_visit_journeys(owner_id,date_precision,idempotency_key)
		values ('${other}','unknown','only-transit') returning id
	) insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind)
		select id,'FR','transit' from added returning journey_id`));
	try {
		expect(await projection(second, "FR")).toEqual(before);
	} finally {
		expect(await call(second, "delete_my_visit", { p_journey_id: id })).toBe(true);
	}
	expect(await projection(second, "FR")).toEqual(before);
});

async function tokyoCounts(caller: SupabaseClient) {
	const args = { p_country_iso2: "JP", p_query: "Tokyo" };
	const rows = z.array(z.object({ name: z.string(), personal_visit_count: z.number() }));
	const current = z.object({ rows }).parse(await call(caller, "discover_destinations", args));
	const curated = rows.parse(await call(caller, "browse_curated_destinations", args));
	const legacy = rows.parse(await call(caller, "browse_destination_cities", args));
	return [current.rows, curated, legacy].map(list => list.find(c => c.name === "도쿄")?.personal_visit_count);
}

it("no-phantom: accepted viewer mixed import retains only dated Osaka when the source is gone", async () => {
	const trip = uuid.parse(await call(client, "create_trip_with_owner", {
		p_title: "mixed import", p_start_date: "2020-01-01", p_end_date: "2099-01-31",
		p_base_currency: "KRW", p_description: "", p_gphotos_album_url: "",
	}));
	const identities: string[] = [];
	const stops: string[] = [];
	let imported: string | undefined;
	try {
		for (const [name, day] of [["도쿄", null], ["오사카", "2020-01-03"]] as const) {
			const city = uuid.parse(sql(`select city_id from public.curated_destination_catalog
				where country_iso2='JP' and name_ko='${name}'`));
			const identity = uuid.parse(await call(client, "confirm_destination_identity", {
				p_trip_id: trip, p_city_id: city, p_country_iso2: "JP", p_provider_place_id: null,
				p_raw_label: name, p_manual_timezone: null, p_resolution_source: "catalog",
			}));
			identities.push(identity);
			const stop = z.object({ id: uuid }).parse(await call(client, "upsert_trip_stop", {
				p_stop_id: null, p_trip_id: trip, p_destination_id: identity, p_position: 100 + stops.length,
				p_local_start_date: day, p_local_end_date: day, p_timezone: "Asia/Tokyo", p_visit_kind: "visit",
			}));
			stops.push(stop.id);
		}
		const args = { p_trip_id: trip, p_stop_ids: stops, p_idempotency_key: crypto.randomUUID() };
		expect((await second.rpc("import_confirmed_trip_visit", args)).error?.message)
			.toContain("trip_visit_import_forbidden");
		expect((await admin.from("trip_members").insert({
			trip_id: trip, user_id: other, role: "viewer", status: "accepted", joined_at: new Date().toISOString(),
		})).error).toBeNull();
		expect((await second.rpc("import_confirmed_trip_visit", args)).error?.message)
			.toContain("visit_attendance_not_confirmed");
		for (const id of stops) {
			await call(second, "set_my_stop_attendance", {
				p_stop_id: id, p_status: "attending", p_join_local_date: null, p_join_local_time: null,
				p_leave_local_date: null, p_leave_local_time: null, p_timezone: null,
			});
		}
		imported = uuid.parse(await call(second, "import_confirmed_trip_visit", args));
		expect(await call(second, "import_confirmed_trip_visit", args)).toBe(imported);
		expect(await tokyoCounts(second)).toEqual([0, 0, 0]);
		expect(await tokyoCounts(client)).toEqual([1, 1, 1]);
		expect(await projection(second, "JP")).toEqual([2, ["JP"], ["JP"], 2]);
		expect(sql(`select source_start,source_end from private.visit_import_periods
			where journey_id='${imported}'`)).toBe("2020-01-01|2099-01-31");
		for (const [user, count] of [[actor, "0"], [other, "1"]] as const) {
			expect(sql(`begin; set local role visit_summary_20261221;
				set local request.jwt.claim.sub='${user}';
				select count(journey_id) from private.visit_import_periods where journey_id='${imported}';
				rollback;`)).toBe(count);
		}
	} finally {
		expect((await admin.from("trips").delete().eq("id", trip)).error).toBeNull();
		if (identities.length) {
			expect((await admin.from("destination_identities").delete().in("id", identities)).error).toBeNull();
		}
	}
	const group = (await readPage(second, "JP")).rows.find(row => row.journey_id === imported);
	expect(group?.destinations.map(d => d.city_name)).toEqual(["Osaka"]);
	expect(await call(second, "list_my_visit_share_destinations")).toMatchObject([
		{ journey_id: imported, city_name: "Osaka", visit_kind: "visited" },
	]);
	expect(await tokyoCounts(second)).toEqual([0, 0, 0]);
	expect(await projection(second, "JP")).toEqual([2, ["JP"], ["JP"], 2]);
	expect(await call(second, "delete_my_visit", { p_journey_id: imported })).toBe(true);
	expect(sql(`select count(*) from private.visit_import_periods where journey_id='${imported}'`)).toBe("0");
});

it("visited-only: upgrade captures attached periods once and never fabricates an orphan date", () => {
	// Stage the pre-upgrade shape by attaching synthetic sources after INSERT.
	// No trigger or row policy is disabled. Run the same set operation as M/10.
	const result = sql(`begin;
		set local request.jwt.claim.sub='${other}';
		create temporary table sources as select label, public.create_trip_with_owner(
			label, begins, ends, '', 'KRW', '') as trip_id from (values
			('later',date '2099-01-01',date '2099-01-31'),
			('past',date '2020-01-01',date '2020-01-31')) s(label,begins,ends);
		with added as (
			insert into public.personal_visit_journeys(owner_id,date_precision,idempotency_key)
			select '${other}','unknown',label from (values ('later'),('past'),('orphan')) s(label)
			returning id,idempotency_key
		) insert into public.personal_visit_destinations(journey_id,source_stop_id,country_iso2,city_name,visit_kind)
			select id,gen_random_uuid(),'PE',idempotency_key,'visited' from added;
		update public.personal_visit_journeys j set source_trip_id=s.trip_id from sources s
			where j.owner_id='${other}' and j.idempotency_key=s.label;
		select private.capture_visit_import_period(null);
		update public.trips set start_date='2021-01-01',end_date='2021-01-31'
			where id=(select trip_id from sources where label='later');
		select private.capture_visit_import_period(null);
		delete from public.trips where id in (select trip_id from sources);
		select string_agg(j.idempotency_key || ':' || coalesce(p.source_end::text,'missing'),',' order by j.idempotency_key)
			from public.personal_visit_journeys j left join private.visit_import_periods p on p.journey_id=j.id
			where j.owner_id='${other}' and j.idempotency_key in ('later','past','orphan')
				and j.source_trip_id is null and j.date_precision='unknown' and j.start_date is null and j.end_date is null;
		set local role authenticated;
		select public.get_my_visit_summary()->>'journeyCount',
			(select string_agg(r#>>'{destinations,0,city_name}',',' order by r#>>'{destinations,0,city_name}')
			 from jsonb_array_elements(public.my_visit_country_page('PE')->'rows') r);
		rollback;`);
	expect(result.split("\n")).toEqual([
		"2", "0", "later:2099-01-31,orphan:missing,past:2020-01-31", "3|orphan,past",
	]);
});

it("no-phantom: period table and capture routines cannot be used directly by API roles", () => {
	for (const role of ["anon", "authenticated", "service_role", "destination_search_20261221"]) {
		expect(sql(`select has_any_column_privilege('${role}','private.visit_import_periods','select'),
			has_any_column_privilege('${role}','private.visit_import_periods','insert,update'),
			has_table_privilege('${role}','private.visit_import_periods','delete'),
			has_function_privilege('${role}','private.capture_visit_import_period(uuid)','execute'),
			has_function_privilege('${role}','private.on_visit_import()','execute')`)).toBe("f|f|f|f|f");
	}
	expect(sql(`begin; set local role visit_summary_20261221;
		select row_security_active('private.visit_import_periods'),has_schema_privilege('private','create'),
			has_table_privilege('private.visit_import_periods','update'),
			has_column_privilege('public.trips','end_date','select'),
			pg_get_userbyid(proowner)=current_user,proconfig
		from pg_proc where oid='private.visit_period_reached(uuid,date,text,date)'::regprocedure;
		rollback;`)).toBe("t|f|f|f|t|{search_path=pg_catalog}");
});

it("visited-only: mixed stops use their own dates across summary, page and picker", async () => {
	const before = await projection(second, "JP");
	const id = uuid.parse(sql(`with added as (
		insert into public.personal_visit_journeys(owner_id,date_precision,start_date,end_date,idempotency_key)
		values ('${other}','day','2020-01-01','2099-01-11','mixed') returning id
	) insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind,
		city_id_snapshot,city_name,local_start_date,local_end_date)
		select id,'JP',kind,city_id,name_ko,day,day from added
		cross join (values ('도쿄','visited',date '2099-01-11'),('도쿄','transit',date '2020-01-01'),
			('오사카','visited',date '2020-01-01')) stops(label,kind,day)
		join public.curated_destination_catalog on name_ko=label and country_iso2='JP'
		returning journey_id`).split("\n")[0]);
	try {
		expect(await tokyoCounts(second)).toEqual([0, 0, 0]);
		expect(await tokyoCounts(client)).toEqual([1, 1, 1]);
		expect(await projection(second, "JP")).toEqual([2, ["JP"], ["JP"], 2]);
		const mixed = (await readPage(second, "JP")).rows.find(row => row.journey_id === id);
		expect(mixed?.destinations.map(d => d.city_name)).toEqual(["오사카"]);
	} finally {
		expect(await call(second, "delete_my_visit", { p_journey_id: id })).toBe(true);
	}
	expect(await projection(second, "JP")).toEqual(before);
});

it("visited-only: undated and current month/year survive, pending periods stay in the ledger", () => {
	const result = sql(`begin;
		with periods as (
			insert into public.personal_visit_journeys(owner_id,date_precision,start_date,end_date,idempotency_key)
			select '${other}', precision_name, begins, ends, label from (values
				('day',current_date,current_date,'today'),
				('day',current_date,current_date+1,'pending'),
				('month',date_trunc('month',current_date)::date,
					(date_trunc('month',current_date)+interval '1 month - 1 day')::date,'month'),
				('year',date_trunc('year',current_date)::date,
					(date_trunc('year',current_date)+interval '1 year - 1 day')::date,'year'),
				('unknown',null,null,'undated')
			) p(precision_name,begins,ends,label) returning id,idempotency_key
		) insert into public.personal_visit_destinations(journey_id,country_iso2,visit_kind,city_name)
			select id,'FR','visited',idempotency_key from periods;
		set local role authenticated;
		set local request.jwt.claim.sub = '${other}';
		select (select count(*) from public.personal_visit_destinations where country_iso2='FR'),
			public.get_my_visit_summary()->>'journeyCount',
			(select string_agg(r#>>'{destinations,0,city_name}',',' order by r#>>'{destinations,0,city_name}')
			 from jsonb_array_elements(public.my_visit_country_page('FR')->'rows') r);
		rollback;`);
	expect(result).toBe("5|5|month,today,undated,year");
});

it("no-phantom: effective summary and search roles have only owner reads under active RLS", async () => {
	for (const name of ["get_my_visit_summary", "browse_curated_destinations", "discover_destinations"]) {
		const role = z.string().regex(/^[a-z0-9_]+$/).parse(sql(`select pg_get_userbyid(proowner)
			from pg_proc where pronamespace='public'::regnamespace and proname='${name}'
			and prosecdef and proconfig=array['search_path=pg_catalog']`));
		expect(sql(`begin; set local role ${role};
			set local request.jwt.claim.sub = '${other}';
			select rolcanlogin,rolinherit,rolsuper,rolbypassrls,has_schema_privilege('public','create'),
				row_security_active('public.personal_visit_journeys'),
				row_security_active('public.personal_visit_destinations'),
				row_security_active('public.personal_quick_city_visits'),
				row_security_active('public.city_catalog'),
				row_security_active('public.curated_destination_catalog'),
				has_column_privilege('public.personal_visit_journeys','title','select'),
				has_table_privilege('public.personal_visit_destinations','update'),
				(select count(id) from public.personal_visit_journeys),
				(select count(journey_id) from public.personal_visit_destinations),
				(select count(city_id) from public.personal_quick_city_visits)
			from pg_roles where rolname=current_user; rollback;`))
			.toBe("f|f|f|f|f|t|t|t|t|t|f|f|1|1|0");
	}
	for (const name of ["get_my_visit_summary", "browse_curated_destinations", "browse_destination_cities", "discover_destinations"]) {
		for (const caller of [anonymous, admin]) {
			const args = name === "get_my_visit_summary" ? {} : { p_country_iso2: "JP" };
			expect([401, 403]).toContain((await caller.rpc(name, args)).status);
		}
	}
});
