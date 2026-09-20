import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { PostgrestError, SupabaseClient } from "@supabase/supabase-js";
import { EventDrivenLockObserver } from "./event_driven_lock_observer";
import {
  GLOBAL_TRIP_TEST_DATA,
  GlobalTripFixture,
  LocalSqlSession,
  type GlobalTripActor,
  type GlobalTripRecord,
} from "./global_trip_test_support";

type RpcResult<T> = {
  readonly data: T | null;
  readonly error: PostgrestError | null;
};
type VisitSummary = {
  readonly journeyCount: number;
  readonly countries: readonly {
    readonly countryIso2: string;
    readonly visitCount: number;
    readonly detailedJourneyCount: number;
    readonly hasLegacyQuickVisits: boolean;
  }[];
  readonly cities: readonly {
    readonly cityId: string;
    readonly countryIso2: string;
    readonly visitCount: number;
  }[];
};
type CatalogCity = {
  readonly city_id: string;
  readonly country_iso2: string;
  readonly name: string;
};

const fixture = new GlobalTripFixture();
const journeyIds = new Set<string>();
const stopIds = new Set<string>();
const destinationIds = new Set<string>();
let nextStopPosition = 100;

function requireData<T>(result: RpcResult<T>): T {
  // Missing feature schema/RPCs must surface at this real feature assertion.
  expect(result.error).toBeNull();
  if (result.data === null)
    throw new TypeError("personal_visit_rpc_data_missing");
  return result.data;
}

function requireUuid(result: RpcResult<unknown>): string {
  const value = requireData(result);
  expect(typeof value).toBe("string");
  if (typeof value !== "string")
    throw new TypeError("personal_visit_uuid_missing");
  return value;
}

async function catalogCity(
  client: SupabaseClient,
  countryIso2: string,
  name: string,
): Promise<CatalogCity> {
  const result = await client
    .from("city_catalog")
    .select("city_id,country_iso2,name")
    .eq("country_iso2", countryIso2)
    .eq("name", name)
    .limit(1)
    .single<CatalogCity>();
  expect(result.error).toBeNull();
  if (result.data === null)
    throw new TypeError("required_catalog_city_missing");
  return result.data;
}

async function createManualVisit(
  actor: GlobalTripActor,
  input: {
    readonly title: string;
    readonly precision: "day" | "month" | "year" | "unknown";
    readonly startDate: string | null;
    readonly endDate: string | null;
    readonly destinations: readonly Record<string, string>[];
  },
): Promise<string> {
  const id = requireUuid(
    await actor.client.rpc("create_manual_visit", {
      p_title: input.title,
      p_date_precision: input.precision,
      p_start_date: input.startDate,
      p_end_date: input.endDate,
      p_destinations: input.destinations,
      p_idempotency_key: crypto.randomUUID(),
    }),
  );
  journeyIds.add(id);
  return id;
}

async function browseVisitCount(
  actor: GlobalTripActor,
  city: CatalogCity,
): Promise<number> {
  const result = await actor.client.rpc("browse_destination_cities", {
    p_country_iso2: city.country_iso2,
    p_query: city.name,
    p_limit: 10,
  });
  const rows = requireData<readonly {
    readonly city_id: string;
    readonly personal_visit_count: number;
  }[]>(result);
  const row = rows.find((candidate) => candidate.city_id === city.city_id);
  expect(row).toBeDefined();
  if (row === undefined) throw new TypeError("catalog_city_browse_missing");
  return row.personal_visit_count;
}

async function createStop(
  actor: GlobalTripActor,
  trip: GlobalTripRecord,
  visitKind: "visit" | "transit" = "visit",
): Promise<string> {
  const location = GLOBAL_TRIP_TEST_DATA.locations.lima;
  const destinationId = requireUuid(
    await actor.client.rpc("confirm_destination_identity", {
      p_trip_id: trip.id,
      p_city_id: null,
      p_country_iso2: location.countryIso2,
      p_provider_place_id: null,
      p_raw_label: location.cityName,
      p_manual_timezone: location.timezone,
      p_resolution_source: "manual",
    }),
  );
  destinationIds.add(destinationId);
  const stop = requireData<{ readonly id: string }>(
    await actor.client.rpc("upsert_trip_stop", {
      p_stop_id: null,
      p_trip_id: trip.id,
      p_destination_id: destinationId,
      p_position: nextStopPosition++,
      p_local_start_date: "2026-09-10",
      p_local_end_date: "2026-09-11",
      p_timezone: location.timezone,
      p_visit_kind: visitKind,
    }),
  );
  stopIds.add(stop.id);
  return stop.id;
}

async function setAttendance(
  actor: GlobalTripActor,
  stopId: string,
  status: "planned" | "attending" | "declined",
): Promise<void> {
  requireData(
    await actor.client.rpc("set_my_stop_attendance", {
      p_stop_id: stopId,
      p_status: status,
      p_join_local_date: null,
      p_join_local_time: null,
      p_leave_local_date: null,
      p_leave_local_time: null,
      p_timezone: null,
    }),
  );
}

async function importVisit(
  actor: GlobalTripActor,
  tripId: string,
  selectedStopIds: readonly string[],
  key: string,
): Promise<RpcResult<unknown>> {
  return actor.client.rpc("import_confirmed_trip_visit", {
    p_trip_id: tripId,
    p_stop_ids: selectedStopIds,
    p_idempotency_key: key,
  });
}

async function removeTrackedFeatureRows(): Promise<void> {
  const { admin } = fixture.ready();
  for (const [table, ids] of [
    ["personal_visit_journeys", journeyIds],
    ["trip_stops", stopIds],
    ["destination_identities", destinationIds],
  ] as const) {
    if (ids.size === 0) continue;
    const result = await admin
      .from(table)
      .delete()
      .in("id", [...ids]);
    expect(result.error).toBeNull();
  }
}

describe("C4 private personal visit history", () => {
  beforeAll(async () => {
    await fixture.initialize();
  }, 60_000);

  afterAll(async () => {
    await removeTrackedFeatureRows();
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("stores an overall manual period, unknown country-only history, and multiple cities", async () => {
    const { owner, runId } = fixture.ready();
    const unknownId = await createManualVisit(owner, {
      title: `${runId}-unknown-country`,
      precision: "unknown",
      startDate: null,
      endDate: null,
      destinations: [{ country_iso2: "PE" }],
    });
    const tokyo = await catalogCity(owner.client, "JP", "Tokyo");
    const osaka = await catalogCity(owner.client, "JP", "Osaka");
    const yearId = await createManualVisit(owner, {
      title: `${runId}-japan-year`,
      precision: "year",
      startDate: "2024-01-01",
      endDate: "2024-12-31",
      destinations: [
        { country_iso2: "JP", city_id: tokyo.city_id },
        { country_iso2: "JP", city_id: osaka.city_id },
      ],
    });

    const journeys = await owner.client
      .from("personal_visit_journeys")
      .select("id,date_precision,start_date,end_date")
      .in("id", [unknownId, yearId])
      .order("id");
    expect(journeys.error).toBeNull();
    expect(journeys.data).toEqual(
      [
        {
          id: unknownId,
          date_precision: "unknown",
          start_date: null,
          end_date: null,
        },
        {
          id: yearId,
          date_precision: "year",
          start_date: "2024-01-01",
          end_date: "2024-12-31",
        },
      ].sort((a, b) => a.id.localeCompare(b.id)),
    );
    const destinations = await owner.client
      .from("personal_visit_destinations")
      .select(
        "journey_id,country_iso2,city_id_snapshot,local_start_date,local_end_date",
      )
      .in("journey_id", [unknownId, yearId]);
    expect(destinations.error).toBeNull();
    expect(destinations.data).toHaveLength(3);
    expect(
      destinations.data?.filter((row) => row.journey_id === unknownId),
    ).toEqual([
      {
        journey_id: unknownId,
        country_iso2: "PE",
        city_id_snapshot: null,
        local_start_date: null,
        local_end_date: null,
      },
    ]);
    expect(
      new Set(
        destinations.data
          ?.filter((row) => row.journey_id === yearId)
          .map((row) => row.city_id_snapshot),
      ),
    ).toEqual(new Set([tokyo.city_id, osaka.city_id]));

    const summary = requireData<VisitSummary>(
      await owner.client.rpc("get_my_visit_summary"),
    );
    expect(summary.journeyCount).toBe(2);
    expect(
      [...summary.countries].sort((a, b) =>
        a.countryIso2.localeCompare(b.countryIso2),
      ),
    ).toEqual([
      {
        countryIso2: "JP",
        visitCount: 1,
        detailedJourneyCount: 1,
        hasLegacyQuickVisits: false,
      },
      {
        countryIso2: "PE",
        visitCount: 1,
        detailedJourneyCount: 1,
        hasLegacyQuickVisits: false,
      },
    ]);
    expect(
      summary.cities
        .map(({ cityId, countryIso2, visitCount }) => ({ cityId, countryIso2, visitCount }))
        .sort((a, b) => a.cityId.localeCompare(b.cityId)),
    ).toEqual(
      [
        { cityId: tokyo.city_id, countryIso2: "JP", visitCount: 1 },
        { cityId: osaka.city_id, countryIso2: "JP", visitCount: 1 },
      ].sort((a, b) => a.cityId.localeCompare(b.cityId)),
    );
  });

  it("deduplicates repeated cities per journey and personalizes browse counts across update and delete", async () => {
    const { outsider, owner, runId } = fixture.ready();
    const tokyo = await catalogCity(owner.client, "JP", "Tokyo");
    const osaka = await catalogCity(owner.client, "JP", "Osaka");
    const ownerTokyoBefore = await browseVisitCount(owner, tokyo);
    const ownerOsakaBefore = await browseVisitCount(owner, osaka);
    expect(await browseVisitCount(outsider, tokyo)).toBe(0);

    const key = crypto.randomUUID();
    const payload = {
      p_title: `${runId}-deduplicated-city`,
      p_date_precision: "unknown",
      p_start_date: null,
      p_end_date: null,
      p_destinations: [
        { country_iso2: "JP", city_id: tokyo.city_id },
        { country_iso2: "JP", city_id: tokyo.city_id },
      ],
      p_idempotency_key: key,
    };
    const id = requireUuid(await owner.client.rpc("create_manual_visit", payload));
    journeyIds.add(id);
    expect(requireUuid(await owner.client.rpc("create_manual_visit", payload))).toBe(id);
    expect(await browseVisitCount(owner, tokyo)).toBe(ownerTokyoBefore + 1);
    expect(await browseVisitCount(outsider, tokyo)).toBe(0);

    const updated = await owner.client.rpc("update_my_visit", {
      p_journey_id: id,
      p_title: `${runId}-updated-city`,
      p_date_precision: "unknown",
      p_start_date: null,
      p_end_date: null,
      p_destinations: [
        { country_iso2: "JP", city_id: osaka.city_id },
        { country_iso2: "JP", city_id: osaka.city_id },
      ],
      p_idempotency_key: key,
    });
    expect(requireUuid(updated)).toBe(id);
    expect(await browseVisitCount(owner, tokyo)).toBe(ownerTokyoBefore);
    expect(await browseVisitCount(owner, osaka)).toBe(ownerOsakaBefore + 1);

    const deleted = await owner.client.rpc("delete_my_visit", {
      p_journey_id: id,
    });
    expect(deleted.error).toBeNull();
    expect(deleted.data).toBeTrue();
    journeyIds.delete(id);
    expect(await browseVisitCount(owner, osaka)).toBe(ownerOsakaBefore);
  });

  it("imports only explicit attending visits and retries the same confirmed payload idempotently", async () => {
    const { admin, editor, owner, trip } = fixture.ready();
    const attending = await createStop(editor, trip);
    const secondAttending = await createStop(editor, trip);
    const planned = await createStop(editor, trip);
    const declined = await createStop(editor, trip);
    const transit = await createStop(editor, trip, "transit");
    await setAttendance(editor, attending, "attending");
    await setAttendance(editor, secondAttending, "attending");
    await setAttendance(editor, planned, "planned");
    await setAttendance(editor, declined, "declined");
    await setAttendance(editor, transit, "attending");
    await setAttendance(owner, planned, "attending");
    const key = crypto.randomUUID();

    const firstId = requireUuid(
      await importVisit(editor, trip.id, [attending], key),
    );
    journeyIds.add(firstId);
    const retryId = requireUuid(
      await importVisit(editor, trip.id, [attending], key),
    );
    const conflict = await importVisit(
      editor,
      trip.id,
      [attending, secondAttending],
      key,
    );

    expect(retryId).toBe(firstId);
    expect(conflict.error?.message).toContain("idempotency_conflict");
    const imported = await editor.client
      .from("personal_visit_destinations")
      .select("source_stop_id,visit_kind")
      .eq("journey_id", firstId);
    expect(imported.error).toBeNull();
    expect(imported.data).toEqual([
      { source_stop_id: attending, visit_kind: "visited" },
    ]);
    const inferred = await admin
      .from("personal_visit_journeys")
      .select("id", { count: "exact", head: true })
      .eq("owner_id", owner.id)
      .eq("source_trip_id", trip.id);
    expect(inferred.error).toBeNull();
    expect(inferred.count).toBe(0);
  });

  it("enforces owner-only RLS and denies outsiders and anonymous callers", async () => {
    const { anonymous, outsider, owner, runId } = fixture.ready();
    const id = await createManualVisit(owner, {
      title: `${runId}-private`,
      precision: "day",
      startDate: "2025-05-01",
      endDate: "2025-05-01",
      destinations: [{ country_iso2: "PE", raw_label: "Private Lima" }],
    });
    const own = await owner.client
      .from("personal_visit_journeys")
      .select("id")
      .eq("id", id);
    const outside = await outsider.client
      .from("personal_visit_journeys")
      .select("id")
      .eq("id", id);
    const outsideChildren = await outsider.client
      .from("personal_visit_destinations")
      .select("id")
      .eq("journey_id", id);
    const outsideUpdate = await outsider.client
      .from("personal_visit_journeys")
      .update({ title: "stolen" })
      .eq("id", id)
      .select("id");
    const outsideDelete = await outsider.client.rpc("delete_my_visit", {
      p_journey_id: id,
    });
    const anonymousSummary = await anonymous.rpc("get_my_visit_summary");

    expect(own.error).toBeNull();
    expect(own.data).toEqual([{ id }]);
    expect(outside.error).toBeNull();
    expect(outside.data).toEqual([]);
    expect(outsideChildren.error).toBeNull();
    expect(outsideChildren.data).toEqual([]);
    expect(outsideUpdate.error?.code).toBe("42501");
    expect(outsideUpdate.data).toBeNull();
    expect(outsideDelete.error).toBeNull();
    expect(outsideDelete.data).toBeFalse();
    expect(anonymousSummary.error).not.toBeNull();
  });

  it("rejects authenticated direct writes while preserving owner RPC mutations", async () => {
    const { owner, trip, runId } = fixture.ready();
    const manualId = await createManualVisit(owner, {
      title: `${runId}-rpc-only`,
      precision: "unknown",
      startDate: null,
      endDate: null,
      destinations: [{ country_iso2: "PE", raw_label: "Lima" }],
    });
    const fabricatedJourneyId = crypto.randomUUID();
    journeyIds.add(fabricatedJourneyId);

    const directJourneyInsert = await owner.client
      .from("personal_visit_journeys")
      .insert({
        id: fabricatedJourneyId,
        owner_id: owner.id,
        source_trip_id: trip.id,
        title: "fabricated import",
        date_precision: "unknown",
        start_date: null,
        end_date: null,
        idempotency_key: crypto.randomUUID(),
      });
    const directDestinationInsert = await owner.client
      .from("personal_visit_destinations")
      .insert({
        id: crypto.randomUUID(),
        journey_id: manualId,
        source_stop_id: crypto.randomUUID(),
        country_iso2: "PE",
        city_name: "fabricated snapshot",
        visit_kind: "visited",
      });
    const directJourneyUpdate = await owner.client
      .from("personal_visit_journeys")
      .update({ title: "direct mutation" })
      .eq("id", crypto.randomUUID());
    const directJourneyDelete = await owner.client
      .from("personal_visit_journeys")
      .delete()
      .eq("id", crypto.randomUUID());
    const directDestinationUpdate = await owner.client
      .from("personal_visit_destinations")
      .update({ city_name: "direct mutation" })
      .eq("id", crypto.randomUUID());
    const directDestinationDelete = await owner.client
      .from("personal_visit_destinations")
      .delete()
      .eq("id", crypto.randomUUID());

    expect([
      directJourneyInsert,
      directDestinationInsert,
      directJourneyUpdate,
      directJourneyDelete,
      directDestinationUpdate,
      directDestinationDelete,
    ].map((result) => result.error?.code)).toEqual([
      "42501",
      "42501",
      "42501",
      "42501",
      "42501",
      "42501",
    ]);

    const updated = await owner.client.rpc("update_my_visit", {
      p_journey_id: manualId,
      p_title: `${runId}-rpc-updated`,
      p_date_precision: "unknown",
      p_start_date: null,
      p_end_date: null,
      p_destinations: [{ country_iso2: "PE", raw_label: "Cusco" }],
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(requireUuid(updated)).toBe(manualId);
    const deleted = await owner.client.rpc("delete_my_visit", {
      p_journey_id: manualId,
    });
    expect(deleted.error).toBeNull();
    expect(deleted.data).toBeTrue();
    journeyIds.delete(manualId);
  });

  it("preserves the immutable visit snapshot and nulls its source after trip deletion", async () => {
    const { admin, outsider, outsiderTrip } = fixture.ready();
    const stopId = await createStop(outsider, outsiderTrip);
    await setAttendance(outsider, stopId, "attending");
    const id = requireUuid(
      await importVisit(
        outsider,
        outsiderTrip.id,
        [stopId],
        crypto.randomUUID(),
      ),
    );
    journeyIds.add(id);
    const before = await admin
      .from("personal_visit_destinations")
      .select("country_iso2,city_name,timezone")
      .eq("journey_id", id)
      .single();
    expect(before.error).toBeNull();
    const deleted = await admin
      .from("trips")
      .delete()
      .eq("id", outsiderTrip.id);
    expect(deleted.error).toBeNull();

    const preserved = await outsider.client
      .from("personal_visit_journeys")
      .select("id,source_trip_id")
      .eq("id", id)
      .single();
    const attemptedUpdate = await outsider.client.rpc("update_my_visit", {
      p_journey_id: id,
      p_title: "rewritten import",
      p_date_precision: "unknown",
      p_start_date: null,
      p_end_date: null,
      p_destinations: [{ country_iso2: "JP", raw_label: "Tokyo" }],
      p_idempotency_key: crypto.randomUUID(),
    });
    const snapshot = await outsider.client
      .from("personal_visit_destinations")
      .select("country_iso2,city_name,timezone")
      .eq("journey_id", id)
      .single();
    expect(preserved.error).toBeNull();
    expect(preserved.data).toEqual({ id, source_trip_id: null });
    expect(attemptedUpdate.error?.message).toContain("imported_visit_immutable");
    expect(snapshot.error).toBeNull();
    expect(snapshot.data).toEqual(before.data);
  });

  it("erases personal history when the owning auth account is deleted", async () => {
    const { admin, viewer, runId } = fixture.ready();
    const id = await createManualVisit(viewer, {
      title: `${runId}-account-erasure`,
      precision: "month",
      startDate: "2023-06-01",
      endDate: "2023-06-30",
      destinations: [{ country_iso2: "PE", raw_label: "Lima" }],
    });
    const deletion = await admin.auth.admin.deleteUser(viewer.id);
    expect(deletion.error).toBeNull();
    const residue = await admin
      .from("personal_visit_journeys")
      .select("id", { count: "exact", head: true })
      .eq("id", id);
    expect(residue.error).toBeNull();
    expect(residue.count).toBe(0);
    journeyIds.delete(id);
  });

  it("waits for attendance status changes and validates the committed status", async () => {
    const { admin, owner, trip } = fixture.ready();
    const stopId = await createStop(owner, trip);
    await setAttendance(owner, stopId, "attending");
    const key = crypto.randomUUID();
    const observer = await EventDrivenLockObserver.open([
      "public.import_confirmed_trip_visit(uuid,uuid[],text)",
    ]);
    let imported: Awaited<ReturnType<typeof importVisit>>;
    try {
      const statusChange = await LocalSqlSession.open();
      const signal = `PERSONAL_VISIT_ATTENDANCE_LOCKED_${crypto.randomUUID()}`;
      try {
        await statusChange.send(
          `begin;
           update public.stop_attendance
           set status = 'declined'
           where stop_id = '${stopId}' and user_id = '${owner.id}';
           select '${signal}';`,
        );
        await statusChange.waitFor(new RegExp(`^${signal}$`, "m"));
        const lockWaits = observer.waitForFunctionLockWaits({
          functionName: "import_confirmed_trip_visit",
          minimumDistinctPids: 1,
        });
        const importPromise = importVisit(owner, trip.id, [stopId], key);
        const blocked = await lockWaits;
        expect(new Set(blocked.map(({ backendPid }) => backendPid)).size).toBe(1);
        await statusChange.close(true);
        imported = await importPromise;
      } finally {
        await statusChange.close();
      }
    } finally {
      await observer.close();
    }
    if (typeof imported.data === "string") journeyIds.add(imported.data);

    expect(imported.error?.message).toContain("visit_attendance_not_confirmed");
    const persisted = await admin
      .from("personal_visit_journeys")
      .select("id", { count: "exact", head: true })
      .eq("owner_id", owner.id)
      .eq("idempotency_key", key);
    expect(persisted.error).toBeNull();
    expect(persisted.count).toBe(0);
  }, 30_000);

  it("serializes duplicate concurrent imports to exactly one journey", async () => {
    const { admin, owner, trip } = fixture.ready();
    const stopId = await createStop(owner, trip);
    await setAttendance(owner, stopId, "attending");
    const key = crypto.randomUUID();
    const observer = await EventDrivenLockObserver.open([
      "public.import_confirmed_trip_visit(uuid,uuid[],text)",
    ]);
    let first: Awaited<ReturnType<typeof importVisit>>;
    let second: Awaited<ReturnType<typeof importVisit>>;
    try {
      const lock = await LocalSqlSession.open();
      const signal = `PERSONAL_VISIT_TRIP_LOCKED_${crypto.randomUUID()}`;
      try {
        await lock.send(
          `begin; select id from public.trips where id = '${trip.id}' for update; select '${signal}';`,
        );
        await lock.waitFor(new RegExp(`^${signal}$`, "m"));
        const lockWaits = observer.waitForFunctionLockWaits({
          functionName: "import_confirmed_trip_visit",
          minimumDistinctPids: 2,
        });
        const firstPromise = importVisit(owner, trip.id, [stopId], key);
        const secondPromise = importVisit(owner, trip.id, [stopId], key);
        const blocked = await lockWaits;
        expect(new Set(blocked.map(({ backendPid }) => backendPid)).size).toBe(2);
        await lock.close(true);
        [first, second] = await Promise.all([firstPromise, secondPromise]);
      } finally {
        await lock.close();
      }
    } finally {
      await observer.close();
    }
    const firstId = requireUuid(first);
    const secondId = requireUuid(second);
    journeyIds.add(firstId);
    expect(secondId).toBe(firstId);
    const persisted = await admin
      .from("personal_visit_journeys")
      .select("id", { count: "exact", head: true })
      .eq("owner_id", owner.id)
      .eq("source_trip_id", trip.id);
    expect(persisted.error).toBeNull();
    expect(persisted.count).toBe(1);
  });
});
