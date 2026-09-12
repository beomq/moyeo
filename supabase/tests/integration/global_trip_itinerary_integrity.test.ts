import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { GlobalTripFixture } from "./global_trip_test_support";

describe("global itinerary direct integrity and destination visibility", () => {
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

  it("keeps stop trip ownership immutable and exposes linked destinations only to members", async () => {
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

    const [confirmerRead, unlinkedMemberRead] = await Promise.all([
      ready.owner.client
        .from("destination_identities")
        .select("id,city_id,country_iso2,city_name,timezone")
        .eq("id", destinationId)
        .single(),
      ready.viewer.client
        .from("destination_identities")
        .select("id")
        .eq("id", destinationId),
    ]);
    expect(confirmerRead.error).toBeNull();
    expect(confirmerRead.data?.id).toBe(destinationId);
    expect(unlinkedMemberRead.error).toBeNull();
    expect(unlinkedMemberRead.data).toEqual([]);

    const stop = await ready.owner.client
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
    expect(stop.error).toBeNull();
    const stopId = stop.data?.id as string;

    const scheduleId = crypto.randomUUID();
    const schedule = await ready.owner.client.from("schedules").insert({
      id: scheduleId,
      trip_id: ready.trip.id,
      stop_id: stopId,
      title: `${ready.runId}-linked-schedule`,
      start_at: null,
      end_at: null,
      status: "wishlist",
      created_by: ready.owner.id,
    });
    expect(schedule.error).toBeNull();

    const [memberDestination, joinedStop, outsiderDestination, anonymousDestination] =
      await Promise.all([
        ready.viewer.client
          .from("destination_identities")
          .select("id,city_id,country_iso2,city_name,timezone")
          .eq("id", destinationId)
          .single(),
        ready.viewer.client
          .from("trip_stops")
          .select(
            "id,destination_identities(id,city_id,country_iso2,city_name,timezone)",
          )
          .eq("id", stopId)
          .single(),
        ready.outsider.client
          .from("destination_identities")
          .select("id")
          .eq("id", destinationId),
        ready.anonymous
          .from("destination_identities")
          .select("id")
          .eq("id", destinationId),
      ]);
    expect(memberDestination.error).toBeNull();
    expect(memberDestination.data).toMatchObject({
      id: destinationId,
      city_id: city.data?.city_id,
      country_iso2: "CH",
      city_name: "Zürich",
      timezone: "Europe/Zurich",
    });
    expect(joinedStop.error).toBeNull();
    expect(joinedStop.data).toMatchObject({
      id: stopId,
      destination_identities: {
        id: destinationId,
        city_id: city.data?.city_id,
        country_iso2: "CH",
        city_name: "Zürich",
        timezone: "Europe/Zurich",
      },
    });
    expect(outsiderDestination.error).toBeNull();
    expect(outsiderDestination.data).toEqual([]);
    expect(anonymousDestination.error).not.toBeNull();

    const moved = await ready.admin
      .from("trip_stops")
      .update({ trip_id: ready.outsiderTrip.id })
      .eq("id", stopId);
    expect(moved.error).not.toBeNull();
    expect(moved.error?.message).toContain("trip_stop_trip_immutable");

    const [preservedStop, preservedSchedule] = await Promise.all([
      ready.admin
        .from("trip_stops")
        .select("id,trip_id")
        .eq("id", stopId)
        .single(),
      ready.admin
        .from("schedules")
        .select("id,trip_id,stop_id")
        .eq("id", scheduleId)
        .single(),
    ]);
    expect(preservedStop.error).toBeNull();
    expect(preservedStop.data).toEqual({ id: stopId, trip_id: ready.trip.id });
    expect(preservedSchedule.error).toBeNull();
    expect(preservedSchedule.data).toEqual({
      id: scheduleId,
      trip_id: ready.trip.id,
      stop_id: stopId,
    });
  });
});
