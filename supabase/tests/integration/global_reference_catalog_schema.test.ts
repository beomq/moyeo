import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture, runLocalSql } from "./global_trip_test_support";

describe("global reference catalog schema", () => {
	const fixture = new GlobalTripFixture();
	const cityIds = [crypto.randomUUID(), crypto.randomUUID(), crypto.randomUUID()].sort();
	const destinationIds: string[] = [];
	const extraUserIds: string[] = [];
	let countryCreated = false;

	beforeAll(async () => {
		await fixture.initialize();
		const { admin, runId } = fixture.ready();
		const country = await admin.from("country_catalog").insert({
			iso2: "ZZ", name_en: runId, default_currency: null,
		});
		expect(country.error).toBeNull();
		countryCreated = true;
		const curatedCountry = await admin.from("curated_country_catalog").insert({
			iso2: "ZZ", name_en: runId, default_currency: "USD",
		});
		expect(curatedCountry.error).toBeNull();
		const cities = await admin.from("city_catalog").insert(cityIds.map((id) => ({
			city_id: id, source: "manual_verified", source_city_id: id,
			country_iso2: "ZZ", name: runId, name_ascii: runId,
			latitude: 0, longitude: 0, timezone: "Etc/UTC", population: 1000,
			catalog_version: runId,
		})));
		expect(cities.error).toBeNull();
		const curatedCities = await admin.from("curated_destination_catalog").insert(cityIds.map((id) => ({
			city_id: id, curated_destination_id: id, country_iso2: "ZZ",
			name_ko: runId, name_ascii: runId, entity_type: "city",
			identity_source: "manual_test", identity_source_id: id,
			default_currency: "USD", timezone_scope: "locality",
			coordinate_timezone_semantics: "test locality",
		})));
		expect(curatedCities.error).toBeNull();
	}, 60_000);

	afterAll(async () => {
		const { admin, runId } = fixture.ready();
		for (const id of destinationIds) {
			expect((await admin.from("destination_identities").delete().eq("id", id)).error).toBeNull();
		}
		for (const id of extraUserIds) {
			expect((await admin.auth.admin.deleteUser(id)).error).toBeNull();
		}
		expect((await admin.from("curated_destination_catalog").delete().in("city_id", cityIds)).error).toBeNull();
		expect((await admin.from("city_catalog").delete().in("city_id", cityIds)).error).toBeNull();
		if (countryCreated) {
			expect((await admin.from("curated_country_catalog").delete().eq("iso2", "ZZ")).error).toBeNull();
			expect((await admin.from("country_catalog").delete().eq("iso2", "ZZ").eq("name_en", runId)).error).toBeNull();
		}
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("advances ascending UUIDs within equal-population pages", async () => {
		// Given three cities with equal population.
		const { owner } = fixture.ready();
		const first = await owner.client.rpc("browse_destination_cities", {
			p_country_iso2: "ZZ", p_limit: 1,
		});
		expect(first.error).toBeNull();
		expect(first.data?.map((row: { city_id: string }) => row.city_id)).toEqual([cityIds[0]]);

		// When the client advances with the returned keyset cursor.
		const second = await owner.client.rpc("browse_destination_cities", {
			p_country_iso2: "ZZ", p_limit: 2,
			p_after_population: 1000, p_after_city_id: cityIds[0],
		});

		// Then no equal-population city is repeated or omitted.
		expect(second.error).toBeNull();
		expect(second.data?.map((row: { city_id: string }) => row.city_id)).toEqual(cityIds.slice(1));
	});

	it("does not invoke timezone validation once per row in a bulk statement", () => {
		// Given ten cities in one statement, rolled back after measurement.
		const result = runLocalSql(`
			begin;
			explain (analyze, format json)
			insert into public.city_catalog
				(city_id,source,source_city_id,country_iso2,name,name_ascii,latitude,longitude,timezone,population,catalog_version)
			select gen_random_uuid(),'manual_verified',gen_random_uuid()::text,
				'ZZ','bulk','bulk',0,0,'Etc/UTC',0,'schema-test'
			from generate_series(1,10);
			rollback;
		`);
		expect(result.succeeded).toBe(true);

		// When PostgreSQL reports actual validator invocation counts.
		const plans = z.array(z.object({
			Triggers: z.array(z.object({ "Trigger Name": z.string(), Calls: z.number() })),
		})).parse(JSON.parse(result.output));
		const calls = plans.flatMap((plan) => plan.Triggers)
			.filter((trigger) => trigger["Trigger Name"].startsWith("city_catalog_validate_timezone"))
			.reduce((sum, trigger) => sum + trigger.Calls, 0);

		// Then validation remains statement-bounded, independent of batch size.
		expect(calls).toBeGreaterThan(0);
		expect(calls).toBeLessThanOrEqual(2);
	});

	it("rolls back a whole batch containing an invalid timezone", async () => {
		const { admin, runId } = fixture.ready();
		// Given one valid and one invalid city in the same batch.
		const ids = [crypto.randomUUID(), crypto.randomUUID()];
		const inserted = await admin.from("city_catalog").insert(ids.map((id, index) => ({
			city_id: id, source: "manual_verified", source_city_id: id,
			country_iso2: "ZZ", name: runId, name_ascii: runId,
			latitude: 0, longitude: 0, population: 0, catalog_version: runId,
			timezone: index === 0 ? "Etc/UTC" : "Mars/Olympus",
		})));
		try {
			// When validation rejects the statement, neither row is committed.
			expect(inserted.error?.code).toBe("22023");
			const remaining = await admin.from("city_catalog").select("city_id").in("city_id", ids);
			expect(remaining.error).toBeNull();
			expect(remaining.data).toEqual([]);
		} finally {
			expect((await admin.from("city_catalog").delete().in("city_id", ids)).error).toBeNull();
		}
	});

	it("rejects an unresolved identity with a null label", async () => {
		// Given a trusted writer, so this tests the database constraint itself.
		const { admin, owner } = fixture.ready();
		const id = crypto.randomUUID();
		destinationIds.push(id);

		// When the required unresolved label is absent.
		const result = await admin.from("destination_identities").insert({
			id, scope: "unresolved", country_iso2: "ZZ",
			resolution_source: "manual", raw_label: null, confirmed_by: owner.id,
		});

		// Then SQL rejects NULL rather than accepting an unknown CHECK result.
		expect(result.error?.code).toBe("23514");
		expect((await admin.from("destination_identities").select("id").eq("id", id)).data).toEqual([]);
	});

	it("preserves an identity while erasing its confirming account", async () => {
		const { admin } = fixture.ready();
		// Given an attribution-only account and its immutable country snapshot.
		const created = await admin.auth.admin.createUser({
			email: `catalog-${crypto.randomUUID()}@example.invalid`,
			password: crypto.randomUUID(), email_confirm: true,
		});
		expect(created.error).toBeNull();
		const user = created.data.user;
		if (user === null) throw new TypeError("catalog_fixture_user_missing");
		extraUserIds.push(user.id);
		const id = crypto.randomUUID();
		destinationIds.push(id);
		const inserted = await admin.from("destination_identities").insert({
			id, scope: "country", country_iso2: "ZZ",
			resolution_source: "manual", confirmed_by: user.id,
		});
		expect(inserted.error).toBeNull();

		// When Auth erases that account.
		const deleted = await admin.auth.admin.deleteUser(user.id);
		if (deleted.error === null) extraUserIds.splice(extraUserIds.indexOf(user.id), 1);

		// Then attribution is cleared without deleting or blocking the snapshot.
		expect(deleted.error).toBeNull();
		const retained = await admin.from("destination_identities")
			.select("id,country_iso2,confirmed_by").eq("id", id).single();
		expect(retained.error).toBeNull();
		expect(retained.data).toEqual({ id, country_iso2: "ZZ", confirmed_by: null });
	});
});
