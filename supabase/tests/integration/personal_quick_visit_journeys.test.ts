import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { PostgrestError } from "@supabase/supabase-js";
import { GlobalTripFixture } from "./global_trip_test_support";

type RpcResult<T> = { readonly data: T | null; readonly error: PostgrestError | null };
type City = { readonly city_id: string; readonly country_iso2: string };
type QuickRow = { readonly city_id: string; readonly undated_visit_count: number };
type Summary = {
  readonly countries: readonly {
    readonly countryIso2: string;
    readonly visitCount: number;
    readonly detailedJourneyCount: number;
    readonly hasLegacyQuickVisits: boolean;
  }[];
  readonly cities: readonly { readonly cityId: string; readonly visitCount: number }[];
};

const fixture = new GlobalTripFixture();
let tokyo: City;
let osaka: City;

function data<T>(result: RpcResult<T>): T {
  expect(result.error).toBeNull();
  if (result.data === null) throw new TypeError("quick_journey_data_missing");
  return result.data;
}

function createJourney(cityIds: readonly string[], key: string) {
  return fixture.ready().owner.client.rpc("create_my_quick_visit_journey", {
    p_city_ids: cityIds,
    p_idempotency_key: key,
  });
}

function convertLegacy(cityIds: readonly string[], key: string) {
  return fixture.ready().owner.client.rpc("convert_my_legacy_quick_visits_to_journey", {
    p_city_ids: cityIds,
    p_idempotency_key: key,
  });
}

async function setLegacy(cityId: string, count: number): Promise<void> {
  data(await fixture.ready().owner.client.rpc("set_my_quick_city_visit_count", {
    p_city_id: cityId,
    p_undated_visit_count: count,
    p_idempotency_key: crypto.randomUUID(),
  }));
}

async function quickRows(): Promise<readonly QuickRow[]> {
  return data(await fixture.ready().owner.client.from("personal_quick_city_visits")
    .select("city_id,undated_visit_count").order("city_id"));
}

async function cityTotal(cityId: string): Promise<number> {
  const summary = data<Summary>(await fixture.ready().owner.client.rpc("get_my_visit_summary"));
  return summary.cities.find((city) => city.cityId === cityId)?.visitCount ?? 0;
}

async function ownerJourneyCount(): Promise<number> {
  const result = await fixture.ready().owner.client.from("personal_visit_journeys")
    .select("id", { count: "exact", head: true });
  expect(result.error).toBeNull();
  return result.count ?? 0;
}

async function ownerCountryJourneyCount(countryIso2: string): Promise<number> {
  const destinations = data<readonly { readonly journey_id: string }[]>(
    await fixture.ready().owner.client.from("personal_visit_destinations")
      .select("journey_id").eq("country_iso2", countryIso2).eq("visit_kind", "visited"),
  );
  return new Set(destinations.map((destination) => destination.journey_id)).size;
}

describe("personal quick visit journeys", () => {
  beforeAll(async () => {
    await fixture.initialize();
    const { owner } = fixture.ready();
    tokyo = data(await owner.client.from("city_catalog").select("city_id,country_iso2")
      .eq("country_iso2", "JP").eq("name", "Tokyo").single<City>());
    osaka = data(await owner.client.from("city_catalog").select("city_id,country_iso2")
      .eq("country_iso2", "JP").eq("name", "Osaka").single<City>());
  }, 60_000);

  afterAll(async () => {
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("creates one unknown-date journey for the selected cities and canonically replays reordered input", async () => {
    const key = crypto.randomUUID();
    const first = data<string>(await createJourney([tokyo.city_id, osaka.city_id], key));
    const retry = data<string>(await createJourney([osaka.city_id, tokyo.city_id], key));
    expect(retry).toBe(first);

    const journey = await fixture.ready().owner.client.from("personal_visit_journeys")
      .select("id,title,date_precision,start_date,end_date").eq("id", first).single();
    expect(journey.error).toBeNull();
    expect(journey.data).toEqual({
      id: first,
      title: null,
      date_precision: "unknown",
      start_date: null,
      end_date: null,
    });
    const destinations = await fixture.ready().owner.client.from("personal_visit_destinations")
      .select("city_id_snapshot,country_iso2,visit_kind").eq("journey_id", first)
      .order("city_id_snapshot");
    expect(destinations.error).toBeNull();
    expect(destinations.data).toEqual([
      { city_id_snapshot: osaka.city_id, country_iso2: "JP", visit_kind: "visited" },
      { city_id_snapshot: tokyo.city_id, country_iso2: "JP", visit_kind: "visited" },
    ].sort((left, right) => left.city_id_snapshot.localeCompare(right.city_id_snapshot)));
  });

  it("serializes concurrent reordered retries to exactly one journey", async () => {
    const before = await ownerJourneyCount();
    const key = crypto.randomUUID();
    const [first, second] = await Promise.all([
      createJourney([tokyo.city_id, osaka.city_id], key),
      createJourney([osaka.city_id, tokyo.city_id], key),
    ]);
    expect(first.error).toBeNull();
    expect(second.error).toBeNull();
    expect(second.data).toBe(first.data);
    expect(await ownerJourneyCount()).toBe(before + 1);
  });

  it("rejects malformed city sets atomically and conflicts on a changed replay payload", async () => {
    const before = await ownerJourneyCount();
    for (const cityIds of [[], [tokyo.city_id, tokyo.city_id], [tokyo.city_id, crypto.randomUUID()]]) {
      const result = await createJourney(cityIds, crypto.randomUUID());
      expect(result.error).not.toBeNull();
    }
    expect(await ownerJourneyCount()).toBe(before);

    const key = crypto.randomUUID();
    data(await createJourney([tokyo.city_id], key));
    const conflict = await createJourney([osaka.city_id], key);
    expect(conflict.error?.message).toContain("idempotency_conflict");
  });

  it("groups one legacy occurrence per selected city without changing either city total", async () => {
    await setLegacy(tokyo.city_id, 2);
    await setLegacy(osaka.city_id, 1);
    const beforeTokyo = await cityTotal(tokyo.city_id);
    const beforeOsaka = await cityTotal(osaka.city_id);
    const beforeCountryJourneys = await ownerCountryJourneyCount("JP");
    const mixedSummary = data<Summary>(await fixture.ready().owner.client.rpc("get_my_visit_summary"));
    expect(mixedSummary.countries.find((country) => country.countryIso2 === "JP")).toEqual({
      countryIso2: "JP",
      visitCount: Math.max(beforeCountryJourneys, 1),
      detailedJourneyCount: beforeCountryJourneys,
      hasLegacyQuickVisits: true,
    });
    const key = crypto.randomUUID();

    const first = data<string>(await convertLegacy([tokyo.city_id, osaka.city_id], key));
    const retry = data<string>(await convertLegacy([osaka.city_id, tokyo.city_id], key));
    expect(retry).toBe(first);
    expect(await quickRows()).toEqual([
      { city_id: tokyo.city_id, undated_visit_count: 1 },
    ]);
    expect(await cityTotal(tokyo.city_id)).toBe(beforeTokyo);
    expect(await cityTotal(osaka.city_id)).toBe(beforeOsaka);
    const afterSummary = data<Summary>(await fixture.ready().owner.client.rpc("get_my_visit_summary"));
    expect(afterSummary.countries.find((country) => country.countryIso2 === "JP")?.detailedJourneyCount)
      .toBe(beforeCountryJourneys + 1);
    expect(afterSummary.countries.find((country) => country.countryIso2 === "JP")?.hasLegacyQuickVisits)
      .toBeTrue();

    const destinations = await fixture.ready().owner.client.from("personal_visit_destinations")
      .select("city_id_snapshot").eq("journey_id", first);
    expect(destinations.error).toBeNull();
    expect(destinations.data?.map((row) => row.city_id_snapshot).sort()).toEqual(
      [tokyo.city_id, osaka.city_id].sort(),
    );
  });

  it("rolls back the whole legacy conversion on underflow", async () => {
    await setLegacy(tokyo.city_id, 1);
    await setLegacy(osaka.city_id, 0);
    const beforeRows = await quickRows();
    const beforeJourneys = await ownerJourneyCount();
    const result = await convertLegacy([tokyo.city_id, osaka.city_id], crypto.randomUUID());
    expect(result.error?.message).toContain("quick_visit_underflow");
    expect(await quickRows()).toEqual(beforeRows);
    expect(await ownerJourneyCount()).toBe(beforeJourneys);
  });

  it("serializes competing legacy conversions so one occurrence is consumed once", async () => {
    await setLegacy(tokyo.city_id, 1);
    const beforeJourneys = await ownerJourneyCount();
    const [first, second] = await Promise.all([
      convertLegacy([tokyo.city_id], crypto.randomUUID()),
      convertLegacy([tokyo.city_id], crypto.randomUUID()),
    ]);
    expect([first, second].filter((result) => result.error === null)).toHaveLength(1);
    expect([first, second].filter((result) => result.error?.message.includes("quick_visit_underflow"))).toHaveLength(1);
    expect((await quickRows()).some((row) => row.city_id === tokyo.city_id)).toBeFalse();
    expect(await ownerJourneyCount()).toBe(beforeJourneys + 1);
  });

  it("keeps creation and legacy consumption owner-scoped and denies anonymous callers", async () => {
    const { anonymous, outsider, owner } = fixture.ready();
    const ownerJourney = data<string>(await createJourney([tokyo.city_id], crypto.randomUUID()));
    const outsiderRead = await outsider.client.from("personal_visit_journeys")
      .select("id").eq("id", ownerJourney);
    expect(outsiderRead.error).toBeNull();
    expect(outsiderRead.data).toEqual([]);

    data(await outsider.client.rpc("set_my_quick_city_visit_count", {
      p_city_id: osaka.city_id,
      p_undated_visit_count: 1,
      p_idempotency_key: crypto.randomUUID(),
    }));
    await setLegacy(osaka.city_id, 0);
    const ownerConversion = await convertLegacy([osaka.city_id], crypto.randomUUID());
    expect(ownerConversion.error?.message).toContain("quick_visit_underflow");
    const outsiderConversion = await outsider.client.rpc("convert_my_legacy_quick_visits_to_journey", {
      p_city_ids: [osaka.city_id],
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(outsiderConversion.error).toBeNull();

    const anonymousCreate = await anonymous.rpc("create_my_quick_visit_journey", {
      p_city_ids: [tokyo.city_id],
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(anonymousCreate.error).not.toBeNull();
    const ownerStillExists = await owner.client.from("personal_visit_journeys")
      .select("id").eq("id", ownerJourney).single();
    expect(ownerStillExists.error).toBeNull();
  });
});
