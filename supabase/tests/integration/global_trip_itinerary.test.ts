import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import {
  GLOBAL_TRIP_TEST_DATA,
  GlobalTripFixture,
  type GlobalTripActor,
} from "./global_trip_test_support";

type CityRow = {
  city_id: string;
  country_iso2: string;
  name: string;
  name_ascii: string;
  timezone: string;
  population: number;
  next_after_population: number;
  next_after_city_id: string;
};

type StopRow = {
  id: string;
  trip_id: string;
  destination_id: string;
  position: number;
  local_start_date: string | null;
  local_end_date: string | null;
  timezone: string | null;
  visit_kind: "visit" | "transit";
};

type StopInput = {
  destinationId: string;
  position: number;
  start: string | null;
  end: string | null;
  timezone: string | null;
  kind?: "visit" | "transit";
};

const stopSelect =
  "id,trip_id,destination_id,position,local_start_date,local_end_date,timezone,visit_kind";
const scheduleSelect =
  "id,trip_id,stop_id,departure_stop_id,arrival_stop_id,local_start_date,local_start_time,timezone,start_at,local_end_date,local_end_time,end_timezone,end_at,status,description";

describe("C1 global itinerary, catalog, stop, and schedule contract", () => {
  const fixture = new GlobalTripFixture();

  beforeAll(async () => {
    await fixture.initialize();
  }, 60_000);

  afterAll(async () => {
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("browses bounded country and city pages with country-scoped aliases", async () => {
    const ready = fixture.ready();
    const [countries1, countries2, anonymousCountries] = await Promise.all([
      ready.owner.client
        .from("country_catalog")
        .select("iso2,name_en,default_currency")
        .order("iso2")
        .range(0, 1),
      ready.owner.client
        .from("country_catalog")
        .select("iso2,name_en,default_currency")
        .order("iso2")
        .range(2, 3),
      ready.anonymous.from("country_catalog").select("iso2").limit(1),
    ]);
    expect(countries1.error).toBeNull();
    expect(countries2.error).toBeNull();
    expect(countries1.data).toHaveLength(2);
    expect(countries2.data).toHaveLength(2);
    expect(
      new Set(
        [...(countries1.data ?? []), ...(countries2.data ?? [])].map(
          (row) => row.iso2,
        ),
      ).size,
    ).toBe(4);
    expect(anonymousCountries.error).not.toBeNull();

    const alias = await browseCities(ready.owner.client, "CH", "Zurich", 1);
    expect(alias).toHaveLength(1);
    expect(alias[0]).toMatchObject({
      country_iso2: GLOBAL_TRIP_TEST_DATA.locations.zurich.countryIso2,
      name: "취리히",
      name_ascii: GLOBAL_TRIP_TEST_DATA.locations.zurich.cityName,
      timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
    });
    expect(await browseCities(ready.owner.client, "CH", "Milano", 10)).toEqual(
      [],
    );

    const page1 = await browseCities(ready.owner.client, "US", null, 1);
    expect(page1).toHaveLength(1);
    const page2 = await browseCities(
      ready.owner.client,
      "US",
      null,
      1,
      page1[0].next_after_population,
      page1[0].next_after_city_id,
    );
    expect(page2).toHaveLength(1);
    expect(page2[0].city_id).not.toBe(page1[0].city_id);
    expect(page2[0].population).toBeLessThanOrEqual(page1[0].population);

    const anonymousCities = await ready.anonymous.rpc(
      "browse_destination_cities",
      browseArgs("CH", null, 1),
    );
    expect(anonymousCities.error).not.toBeNull();
    expect(anonymousCities.data).toBeNull();
  });

  it("keeps repeated overlapping destinations ordered and validates unknown dates", async () => {
    const ready = fixture.ready();
    const zurich = await confirmDestination(
      ready.owner,
      ready.trip.id,
      "CH",
      "Zurich",
    );
    const milano = await confirmDestination(
      ready.owner,
      ready.trip.id,
      "IT",
      "Milano",
    );
    const first = await createStop(ready.owner, ready.trip.id, {
      destinationId: zurich,
      position: 0,
      start: "2026-09-01",
      end: "2026-09-05",
      timezone: "Europe/Zurich",
    });
    const overlap = await createStop(ready.editor, ready.trip.id, {
      destinationId: milano,
      position: 1,
      start: "2026-09-04",
      end: "2026-09-07",
      timezone: "Europe/Rome",
    });
    const repeat = await createStop(ready.owner, ready.trip.id, {
      destinationId: zurich,
      position: 2,
      start: "2026-09-06",
      end: "2026-09-09",
      timezone: "Europe/Zurich",
    });
    const unknown = await createStop(ready.editor, ready.trip.id, {
      destinationId: milano,
      position: 3,
      start: null,
      end: null,
      timezone: null,
      kind: "transit",
    });
    expect(first.destination_id).toBe(repeat.destination_id);
    expect(overlap.local_start_date).toBe("2026-09-04");
    expect(unknown).toMatchObject({
      local_start_date: null,
      local_end_date: null,
      timezone: null,
      visit_kind: "transit",
    });

    const ordered = [repeat.id, overlap.id, first.id, unknown.id];
    const reorder = await ready.owner.client.rpc("reorder_trip_stops", {
      p_trip_id: ready.trip.id,
      p_ordered_stop_ids: ordered,
    });
    expect(reorder.error).toBeNull();
    expect(
      (reorder.data as StopRow[] | null)?.map((row) => [row.id, row.position]),
    ).toEqual(ordered.map((id, position) => [id, position]));

    const before = await readStops(ready.admin, ready.trip.id);
    const [partial, invalidZone, incompleteOrder] = await Promise.all([
      ready.owner.client.rpc(
        "upsert_trip_stop",
        stopArgs(ready.trip.id, zurich, 4, "2026-09-10", null, "Europe/Zurich"),
      ),
      ready.owner.client.rpc(
        "upsert_trip_stop",
        stopArgs(
          ready.trip.id,
          zurich,
          4,
          "2026-09-10",
          "2026-09-11",
          "Zurich/+02:00",
        ),
      ),
      ready.owner.client.rpc("reorder_trip_stops", {
        p_trip_id: ready.trip.id,
        p_ordered_stop_ids: ordered.slice(0, 3),
      }),
    ]);
    expect(
      [partial, invalidZone, incompleteOrder].every(
        ({ error }) => error !== null,
      ),
    ).toBeTrue();
    expect(await readStops(ready.admin, ready.trip.id)).toEqual(before);
  });

  it("represents cross-stop transport once and rolls back a reversed instant", async () => {
    const ready = fixture.ready();
    const zurich = await confirmDestination(
      ready.owner,
      ready.trip.id,
      "CH",
      "Zurich",
    );
    const milano = await confirmDestination(
      ready.owner,
      ready.trip.id,
      "IT",
      "Milano",
    );
    const departure = await createStop(ready.owner, ready.trip.id, {
      destinationId: zurich,
      position: 10,
      start: "2026-09-10",
      end: "2026-09-10",
      timezone: "Europe/Zurich",
    });
    const arrival = await createStop(ready.owner, ready.trip.id, {
      destinationId: milano,
      position: 11,
      start: "2026-09-11",
      end: "2026-09-11",
      timezone: "Europe/Rome",
    });
    const scheduleId = await insertLegacySchedule(
      ready.owner,
      ready.trip.id,
      "cross-stop-train",
    );
    const movementArgs = {
      p_schedule_id: scheduleId,
      p_trip_id: ready.trip.id,
      p_stop_id: null,
      p_departure_stop_id: departure.id,
      p_arrival_stop_id: arrival.id,
      p_local_start_date: "2026-09-10",
      p_local_start_time: "23:30:00",
      p_timezone: "Europe/Zurich",
      p_start_at: "2026-09-10T21:30:00Z",
      p_local_end_date: "2026-09-11",
      p_local_end_time: "01:00:00",
      p_end_timezone: "Europe/Rome",
      p_end_at: "2026-09-10T23:00:00Z",
      p_status: "confirmed",
    };
    const movement = await ready.owner.client
      .rpc("upsert_schedule_context", movementArgs)
      .single();
    expect(movement.error).toBeNull();
    expect(movement.data).toMatchObject({
      id: scheduleId,
      stop_id: null,
      departure_stop_id: departure.id,
      arrival_stop_id: arrival.id,
    });
    const fromEitherStop = await ready.owner.client
      .from("schedules")
      .select("id")
      .eq("trip_id", ready.trip.id)
      .or(
        `departure_stop_id.eq.${departure.id},arrival_stop_id.eq.${arrival.id}`,
      );
    expect(fromEitherStop.error).toBeNull();
    expect(fromEitherStop.data).toEqual([{ id: scheduleId }]);

    const before = await readSchedule(ready.admin, scheduleId);
    const reversed = await ready.owner.client.rpc("upsert_schedule_context", {
      ...movementArgs,
      p_end_at: "2026-09-10T20:30:00Z",
    });
    expect(reversed.error).not.toBeNull();
    expect(await readSchedule(ready.admin, scheduleId)).toEqual(before);
  });

  it("confirms an undated wishlist in place without changing its ID or votes", async () => {
    const ready = fixture.ready();
    const destination = await confirmDestination(
      ready.owner,
      ready.trip.id,
      "GB",
      "London",
    );
    const stop = await createStop(ready.owner, ready.trip.id, {
      destinationId: destination,
      position: 20,
      start: "2026-09-15",
      end: "2026-09-17",
      timezone: "Europe/London",
    });
    const scheduleId = crypto.randomUUID();
    const wishlist = await ready.owner.client.from("schedules").insert({
      id: scheduleId,
      trip_id: ready.trip.id,
      title: `${ready.runId}-wishlist`,
      description: "keep-this-memo",
      start_at: null,
      end_at: null,
      status: "wishlist",
      created_by: ready.owner.id,
    });
    expect(wishlist.error).toBeNull();
    const votes = await Promise.all([
      ready.owner.client.from("schedule_votes").insert({
        trip_id: ready.trip.id,
        schedule_id: scheduleId,
        user_id: ready.owner.id,
        vote: true,
      }),
      ready.viewer.client.from("schedule_votes").insert({
        trip_id: ready.trip.id,
        schedule_id: scheduleId,
        user_id: ready.viewer.id,
        vote: false,
      }),
    ]);
    expect(votes.every(({ error }) => error === null)).toBeTrue();

    const confirmed = await ready.editor.client
      .rpc("upsert_schedule_context", {
        p_schedule_id: scheduleId,
        p_trip_id: ready.trip.id,
        p_stop_id: stop.id,
        p_departure_stop_id: null,
        p_arrival_stop_id: null,
        p_local_start_date: "2026-09-16",
        p_local_start_time: "09:00:00",
        p_timezone: "Europe/London",
        p_start_at: "2026-09-16T08:00:00Z",
        p_local_end_date: "2026-09-16",
        p_local_end_time: "10:30:00",
        p_end_timezone: "Europe/London",
        p_end_at: "2026-09-16T09:30:00Z",
        p_status: "confirmed",
      })
      .single();
    expect(confirmed.error).toBeNull();
    expect(confirmed.data).toMatchObject({
      id: scheduleId,
      status: "confirmed",
      stop_id: stop.id,
      description: "keep-this-memo",
    });
    const preserved = await ready.owner.client
      .from("schedule_votes")
      .select("schedule_id,user_id,vote")
      .eq("schedule_id", scheduleId)
      .order("user_id");
    expect(preserved.error).toBeNull();
    expect(preserved.data).toEqual(
      [
        { schedule_id: scheduleId, user_id: ready.owner.id, vote: true },
        { schedule_id: scheduleId, user_id: ready.viewer.id, vote: false },
      ].sort((left, right) => left.user_id.localeCompare(right.user_id)),
    );
  });

  it("denies viewers, outsiders, and cross-trip stop identities without mutation", async () => {
    const ready = fixture.ready();
    const mainDestination = await confirmDestination(
      ready.owner,
      ready.trip.id,
      "CH",
      "Zurich",
    );
    const foreignDestination = await confirmDestination(
      ready.outsider,
      ready.outsiderTrip.id,
      "IT",
      "Milano",
    );
    const foreignStop = await createStop(
      ready.outsider,
      ready.outsiderTrip.id,
      {
        destinationId: foreignDestination,
        position: 0,
        start: "2026-09-20",
        end: "2026-09-21",
        timezone: "Europe/Rome",
      },
    );
    const deniedScheduleId = await insertLegacySchedule(
      ready.owner,
      ready.trip.id,
      "cross-trip-stop-denial",
    );
    const beforeMain = await readStops(ready.admin, ready.trip.id);
    const beforeForeign = await readStops(ready.admin, ready.outsiderTrip.id);
    const beforeSchedule = await readSchedule(ready.admin, deniedScheduleId);
    const deniedArgs = stopArgs(
      ready.trip.id,
      mainDestination,
      30,
      null,
      null,
      null,
    );
    const [viewer, outsider, crossTrip, crossTripSchedule] = await Promise.all([
      ready.viewer.client.rpc("upsert_trip_stop", deniedArgs),
      ready.outsider.client.rpc("upsert_trip_stop", deniedArgs),
      ready.owner.client.rpc("upsert_trip_stop", {
        ...deniedArgs,
        p_stop_id: foreignStop.id,
      }),
      ready.owner.client.rpc("upsert_schedule_context", {
        p_schedule_id: deniedScheduleId,
        p_trip_id: ready.trip.id,
        p_stop_id: foreignStop.id,
        p_departure_stop_id: null,
        p_arrival_stop_id: null,
        p_local_start_date: "2026-09-20",
        p_local_start_time: null,
        p_timezone: "Europe/Rome",
        p_start_at: null,
        p_local_end_date: null,
        p_local_end_time: null,
        p_end_timezone: null,
        p_end_at: null,
        p_status: "confirmed",
      }),
    ]);
    expect(
      [viewer, outsider, crossTrip, crossTripSchedule].every(
        ({ error }) => error !== null,
      ),
    ).toBeTrue();
    expect(await readStops(ready.admin, ready.trip.id)).toEqual(beforeMain);
    expect(await readStops(ready.admin, ready.outsiderTrip.id)).toEqual(
      beforeForeign,
    );
    expect(await readSchedule(ready.admin, deniedScheduleId)).toEqual(
      beforeSchedule,
    );
  });
});

function browseArgs(
  countryIso2: string,
  query: string | null,
  limit: number,
  afterPopulation: number | null = null,
  afterCityId: string | null = null,
) {
  return {
    p_country_iso2: countryIso2,
    p_query: query,
    p_after_population: afterPopulation,
    p_after_city_id: afterCityId,
    p_limit: limit,
  };
}

async function browseCities(
  client: SupabaseClient,
  countryIso2: string,
  query: string | null,
  limit: number,
  afterPopulation: number | null = null,
  afterCityId: string | null = null,
): Promise<CityRow[]> {
  const result = await client.rpc(
    "browse_destination_cities",
    browseArgs(countryIso2, query, limit, afterPopulation, afterCityId),
  );
  expect(result.error).toBeNull();
  expect(Array.isArray(result.data)).toBeTrue();
  return result.data as CityRow[];
}

async function confirmDestination(
  actor: GlobalTripActor,
  tripId: string,
  countryIso2: string,
  query: string,
): Promise<string> {
  const cities = await browseCities(actor.client, countryIso2, query, 10);
  const sourceCityId = new Map([
    ["CH:Zürich", "2657896"],
    ["CH:Zurich", "2657896"],
    ["IT:Milano", "3173435"],
    ["GB:London", "2643743"],
    ["US:New York", "5128581"],
    ["US:Los Angeles", "5368361"],
    ["PE:Lima", "3936456"],
  ]).get(`${countryIso2}:${query}`);
  if (sourceCityId === undefined) throw new TypeError("unknown_itinerary_fixture_city");
  const expected = await actor.client.from("city_catalog").select("city_id")
    .eq("source", "geonames").eq("source_city_id", sourceCityId)
    .eq("country_iso2", countryIso2).single();
  expect(expected.error).toBeNull();
  const city = cities.find(
    (row) => row.city_id === expected.data?.city_id,
  );
  expect(city).toBeDefined();
  const result = await actor.client.rpc("confirm_destination_identity", {
    p_trip_id: tripId,
    p_city_id: city?.city_id ?? null,
    p_country_iso2: countryIso2,
    p_provider_place_id: null,
    p_raw_label: null,
    p_manual_timezone: null,
    p_resolution_source: "catalog",
  });
  expect(result.error).toBeNull();
  expect(typeof result.data).toBe("string");
  return result.data as string;
}

function stopArgs(
  tripId: string,
  destinationId: string,
  position: number,
  start: string | null,
  end: string | null,
  timezone: string | null,
  kind: "visit" | "transit" = "visit",
) {
  return {
    p_stop_id: null,
    p_trip_id: tripId,
    p_destination_id: destinationId,
    p_position: position,
    p_local_start_date: start,
    p_local_end_date: end,
    p_timezone: timezone,
    p_visit_kind: kind,
  };
}

async function createStop(
  actor: GlobalTripActor,
  tripId: string,
  input: StopInput,
): Promise<StopRow> {
  const result = await actor.client
    .rpc(
      "upsert_trip_stop",
      stopArgs(
        tripId,
        input.destinationId,
        input.position,
        input.start,
        input.end,
        input.timezone,
        input.kind,
      ),
    )
    .single();
  expect(result.error).toBeNull();
  expect(result.data).not.toBeNull();
  return result.data as StopRow;
}

async function readStops(admin: SupabaseClient, tripId: string) {
  const result = await admin
    .from("trip_stops")
    .select(stopSelect)
    .eq("trip_id", tripId)
    .order("position")
    .order("id");
  expect(result.error).toBeNull();
  return result.data as StopRow[];
}

async function insertLegacySchedule(
  actor: GlobalTripActor,
  tripId: string,
  title: string,
) {
  const id = crypto.randomUUID();
  const result = await actor.client.from("schedules").insert({
    id,
    trip_id: tripId,
    title,
    start_at: "2026-09-10T21:30:00Z",
    end_at: "2026-09-10T23:00:00Z",
    status: "confirmed",
    created_by: actor.id,
  });
  expect(result.error).toBeNull();
  return id;
}

async function readSchedule(admin: SupabaseClient, scheduleId: string) {
  const result = await admin
    .from("schedules")
    .select(scheduleSelect)
    .eq("id", scheduleId)
    .single();
  expect(result.error).toBeNull();
  return result.data;
}
