import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { GlobalTripFixture, readLocalSupabaseStatus } from "./global_trip_test_support";

const fixture = new GlobalTripFixture();
let token = "";
const createdIdentityIds: string[] = [];

async function rpc(name: string, body: object): Promise<{ status: number; body: any }> {
	const status = readLocalSupabaseStatus();
	const response = await fetch(new URL(`/rest/v1/rpc/${name}`, status.apiUrl), {
		method: "POST",
		headers: { apikey: status.anonKey, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
		body: JSON.stringify(body), signal: AbortSignal.timeout(30_000),
	});
	return { status: response.status, body: await response.json() };
}

describe("curated destination catalog HTTP contract", () => {
	beforeAll(async () => {
		await fixture.initialize();
		const session = await fixture.ready().owner.client.auth.getSession();
		token = session.data.session?.access_token ?? "";
		expect(token).not.toBe("");
	}, 60_000);

	afterAll(async () => {
		const { admin } = fixture.ready();
		for (const id of createdIdentityIds) expect((await admin.from("destination_identities").delete().eq("id",id)).error).toBeNull();
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("lists exactly the 87 curated countries and current currency exceptions", async () => {
		const result=await rpc("list_curated_destination_countries",{});
		expect(result.status).toBe(200);
		expect(result.body).toHaveLength(87);
		expect(result.body.find((x:any)=>x.iso2==="BG")).toEqual({iso2:"BG",name_en:"Bulgaria",default_currency:"EUR"});
		expect(result.body.find((x:any)=>x.iso2==="PA")).toEqual({iso2:"PA",name_en:"Panama",default_currency:"USD"});
	});

	it("searches Korean and English aliases and returns safe timezone metadata", async () => {
		const korean=await rpc("browse_curated_destinations",{p_country_iso2:"JP",p_query:"도쿄",p_limit:5});
		const english=await rpc("browse_curated_destinations",{p_country_iso2:"JP",p_query:"Tokyo",p_limit:5});
		expect(korean.status).toBe(200); expect(english.status).toBe(200);
		expect(korean.body[0]).toMatchObject({name:"도쿄",name_ascii:"Tokyo",default_currency:"JPY",entity_type:"city",timezone_scope:"locality"});
		expect(english.body.map((x:any)=>x.city_id)).toContain(korean.body[0].city_id);
		const region=await rpc("browse_curated_destinations",{p_country_iso2:"AT",p_query:"바하우",p_limit:5});
		expect(region.body[0]).toMatchObject({entity_type:"region",timezone_scope:"representative_point"});
	});

	it("searches Korean and English aliases globally before country selection", async () => {
		const korean=await rpc("browse_curated_destinations",{p_country_iso2:null,p_query:"도쿄",p_limit:5});
		const english=await rpc("browse_curated_destinations",{p_country_iso2:null,p_query:"Tokyo",p_limit:5});
		expect(korean.status).toBe(200); expect(english.status).toBe(200);
		expect(korean.body[0]).toMatchObject({country_iso2:"JP",name:"도쿄",name_ascii:"Tokyo"});
		expect(english.body.map((x:any)=>x.city_id)).toContain(korean.body[0].city_id);
		const unbounded=await rpc("browse_curated_destinations",{p_country_iso2:null,p_query:null,p_limit:5});
		expect(unbounded.status).toBe(400);

		const firstPage=await rpc("browse_curated_destinations",{p_country_iso2:null,p_query:"a",p_limit:2});
		expect(firstPage.status).toBe(200); expect(firstPage.body).toHaveLength(2);
		const tail=firstPage.body[1];
		const secondPage=await rpc("browse_curated_destinations",{p_country_iso2:null,p_query:"a",p_limit:2,p_after_population:tail.next_after_population,p_after_city_id:tail.next_after_city_id});
		expect(secondPage.status).toBe(200); expect(secondPage.body).toHaveLength(2);
		expect(secondPage.body.map((x:any)=>x.city_id)).not.toContain(firstPage.body[0].city_id);
		expect(secondPage.body.map((x:any)=>x.city_id)).not.toContain(firstPage.body[1].city_id);
	});

	it("paginates with the existing population and UUID cursor", async () => {
		const first=await rpc("browse_curated_destinations",{p_country_iso2:"KR",p_limit:2});
		expect(first.status).toBe(200); expect(first.body).toHaveLength(2);
		const tail=first.body[1];
		const second=await rpc("browse_curated_destinations",{p_country_iso2:"KR",p_limit:2,p_after_population:tail.next_after_population,p_after_city_id:tail.next_after_city_id});
		expect(second.status).toBe(200); expect(second.body).toHaveLength(2);
		expect(second.body.map((x:any)=>x.city_id)).not.toContain(first.body[0].city_id);
		expect(second.body.map((x:any)=>x.city_id)).not.toContain(first.body[1].city_id);
	});

	it("creates a catalog confirmation from a curated result", async () => {
		const browse=await rpc("browse_curated_destinations",{p_country_iso2:"JP",p_query:"도쿄",p_limit:1});
		const city=browse.body[0];
		const confirmed=await rpc("confirm_destination_identity",{p_trip_id:fixture.ready().trip.id,p_city_id:city.city_id,p_country_iso2:"JP",p_provider_place_id:null,p_raw_label:"도쿄",p_manual_timezone:null,p_resolution_source:"catalog"});
		expect(confirmed.status).toBe(200); expect(confirmed.body).toMatch(/^[0-9a-f-]{36}$/);
		createdIdentityIds.push(confirmed.body);
	});

	it("retains referenced legacy rows while hiding them from browse", async () => {
		const { admin }=fixture.ready();
		const identity=await admin.from("destination_identities").select("id,city_id,country_iso2,city_name,trip_stops(id)").eq("country_iso2","AF").eq("city_name","Kabul").single();
		expect(identity.error).toBeNull(); expect(identity.data?.trip_stops).toHaveLength(1);
		const hidden=await rpc("browse_curated_destinations",{p_country_iso2:"AF",p_limit:5});
		expect(hidden.status).toBe(200); expect(hidden.body).toEqual([]);
	});
});
