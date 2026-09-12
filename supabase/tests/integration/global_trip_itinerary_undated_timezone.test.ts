import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { GlobalTripFixture } from "./global_trip_test_support";

describe("global itinerary undated stop timezone contract", () => {
  const fixture = new GlobalTripFixture();
  let destinationId: string | undefined;

  beforeAll(async () => {
    await fixture.initialize();
  }, 60_000);

  afterAll(async () => {
    const ready = fixture.ready();
    expect(await fixture.cleanup()).toBe(0);
    if (destinationId !== undefined) {
      const removed = await ready.admin
        .from("destination_identities")
        .delete()
        .eq("id", destinationId);
      expect(removed.error).toBeNull();
    }
  }, 60_000);

  it("retains a valid timezone with unknown dates and rejects an invalid timezone", async () => {
    const ready = fixture.ready();
    const city = await ready.owner.client
      .from("city_catalog")
      .select("city_id")
      .eq("source", "geonames")
      .eq("source_city_id", "2657896")
      .eq("country_iso2", "CH")
      .single();
    expect(city.error).toBeNull();

    const destination = await ready.owner.client.rpc(
      "confirm_destination_identity",
      {
        p_trip_id: ready.trip.id,
        p_city_id: city.data?.city_id ?? null,
        p_country_iso2: "CH",
        p_provider_place_id: null,
        p_raw_label: null,
        p_manual_timezone: null,
        p_resolution_source: "catalog",
      },
    );
    expect(destination.error).toBeNull();
    destinationId = destination.data as string;

    const valid = await ready.owner.client
      .rpc("upsert_trip_stop", {
        p_stop_id: null,
        p_trip_id: ready.trip.id,
        p_destination_id: destinationId,
        p_position: 0,
        p_local_start_date: null,
        p_local_end_date: null,
        p_timezone: "Europe/Zurich",
        p_visit_kind: "visit",
      })
      .single();
    expect(valid.error).toBeNull();
    expect(valid.data).toMatchObject({
      local_start_date: null,
      local_end_date: null,
      timezone: "Europe/Zurich",
    });

    const invalid = await ready.owner.client.rpc("upsert_trip_stop", {
      p_stop_id: null,
      p_trip_id: ready.trip.id,
      p_destination_id: destinationId,
      p_position: 1,
      p_local_start_date: null,
      p_local_end_date: null,
      p_timezone: "Zurich/+02:00",
      p_visit_kind: "visit",
    });
    expect(invalid.error).not.toBeNull();

    const stops = await ready.admin
      .from("trip_stops")
      .select("position,timezone")
      .eq("trip_id", ready.trip.id)
      .order("position");
    expect(stops.error).toBeNull();
    expect(stops.data).toEqual([
      { position: 0, timezone: "Europe/Zurich" },
    ]);
  });
});
