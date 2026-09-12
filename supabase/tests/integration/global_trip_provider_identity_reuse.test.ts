import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";
import {
  GlobalTripFixture,
  type GlobalTripActor,
} from "./global_trip_test_support";

const GOOGLE_COUNTRY = "CH";
const GOOGLE_LABEL = "Zürich Hauptbahnhof";
const GOOGLE_TIMEZONE = "Europe/Zurich";
const uuidSchema = z.string().uuid();
const destinationIdentityRowSchema = z.object({
  id: uuidSchema,
  scope: z.string(),
  city_id: uuidSchema.nullable(),
  country_iso2: z.string(),
  admin1_code: z.string().nullable(),
  admin1_name: z.string().nullable(),
  city_name: z.string().nullable(),
  latitude: z.number().nullable(),
  longitude: z.number().nullable(),
  timezone: z.string().nullable(),
  resolution_source: z.string(),
  provider_place_id: z.string(),
  raw_label: z.string().nullable(),
  confirmed_by: uuidSchema.nullable(),
  confirmed_at: z.string(),
}).readonly();

type DestinationIdentityRow = z.infer<typeof destinationIdentityRowSchema>;

const identityColumns =
  "id,scope,city_id,country_iso2,admin1_code,admin1_name,city_name,latitude,longitude,timezone,resolution_source,provider_place_id,raw_label,confirmed_by,confirmed_at";

describe("global provider destination identity reuse", () => {
  const fixture = new GlobalTripFixture();
  const providerPlaceIds = new Set<string>();

  beforeAll(async () => {
    await fixture.initialize();
  }, 60_000);

  afterAll(async () => {
    const ready = fixture.ready();
    if (providerPlaceIds.size > 0) {
      const removed = await ready.admin
        .from("destination_identities")
        .delete()
        .in("provider_place_id", [...providerPlaceIds]);
      expect(removed.error).toBeNull();
    }
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("reuses one UUID across trips without overwriting or exposing the first confirmation metadata", async () => {
    const ready = fixture.ready();
    const providerPlaceId = providerId(ready.runId, "cross-owner");
    providerPlaceIds.add(providerPlaceId);

    const firstId = await confirmGoogleIdentity(
      ready.owner,
      ready.trip.id,
      providerPlaceId,
    );
    const before = await readIdentity(ready.admin, providerPlaceId);

    const [sameTripViewerId, crossOwnerId] = await Promise.all([
      confirmGoogleIdentity(ready.viewer, ready.trip.id, providerPlaceId),
      confirmGoogleIdentity(
        ready.outsider,
        ready.outsiderTrip.id,
        providerPlaceId,
      ),
    ]);
    const after = await readIdentity(ready.admin, providerPlaceId);

    expect(sameTripViewerId).toBe(firstId);
    expect(crossOwnerId).toBe(firstId);
    expect(after).toEqual(before);
    expect(after.confirmed_by).toBe(ready.owner.id);

    const privateRead = await ready.outsider.client
      .from("destination_identities")
      .select(identityColumns)
      .eq("id", firstId);
    expect(privateRead.error).toBeNull();
    expect(privateRead.data).toEqual([]);
  });

  it("serializes concurrent repeated confirmations onto one provider UUID", async () => {
    const ready = fixture.ready();
    const providerPlaceId = providerId(ready.runId, "concurrent");
    providerPlaceIds.add(providerPlaceId);

    const attempts = await Promise.allSettled(
      Array.from({ length: 8 }, (_, index) =>
        confirmGoogleIdentity(
          index % 2 === 0 ? ready.owner : ready.outsider,
          index % 2 === 0 ? ready.trip.id : ready.outsiderTrip.id,
          providerPlaceId,
        ),
      ),
    );
    expect(attempts.filter((attempt) => attempt.status === "rejected")).toEqual(
      [],
    );
    const confirmations = attempts.map((attempt) => {
      if (attempt.status === "rejected") throw attempt.reason;
      return attempt.value;
    });

    expect(new Set(confirmations).size).toBe(1);
    const stored = await ready.admin
      .from("destination_identities")
      .select("id")
      .eq("provider_place_id", providerPlaceId);
    expect(stored.error).toBeNull();
    expect(stored.data).toEqual([{ id: confirmations[0] }]);
  });

  it("rejects incompatible reuse with a clear conflict and preserves the stored identity", async () => {
    const ready = fixture.ready();
    const providerPlaceId = providerId(ready.runId, "conflict");
    providerPlaceIds.add(providerPlaceId);

    await confirmGoogleIdentity(ready.owner, ready.trip.id, providerPlaceId);
    const before = await readIdentity(ready.admin, providerPlaceId);
    const baseArgs = googleIdentityArgs(
      ready.outsiderTrip.id,
      providerPlaceId,
    );
    const conflicts = await Promise.all([
      ready.outsider.client.rpc("confirm_destination_identity", {
        ...baseArgs,
        p_raw_label: "Mismatched private label",
      }),
      ready.outsider.client.rpc("confirm_destination_identity", {
        ...baseArgs,
        p_country_iso2: "US",
      }),
      ready.outsider.client.rpc("confirm_destination_identity", {
        ...baseArgs,
        p_manual_timezone: "UTC",
      }),
      ready.outsider.client.rpc("confirm_destination_identity", {
        ...baseArgs,
        p_resolution_source: "manual",
      }),
    ]);

    for (const conflict of conflicts) {
      expect(conflict.data).toBeNull();
      expect(conflict.error?.message).toBe("provider_identity_conflict");
      expect(JSON.stringify(conflict.error)).not.toContain(ready.owner.id);
    }
    expect(await readIdentity(ready.admin, providerPlaceId)).toEqual(before);
  });

  it("requires authentication and accepted trip membership before provider lookup or creation", async () => {
    const ready = fixture.ready();
    const providerPlaceId = providerId(ready.runId, "authorization");
    providerPlaceIds.add(providerPlaceId);

    const [anonymous, crossTrip] = await Promise.all([
      ready.anonymous.rpc(
        "confirm_destination_identity",
        googleIdentityArgs(ready.trip.id, providerPlaceId),
      ),
      ready.outsider.client.rpc(
        "confirm_destination_identity",
        googleIdentityArgs(ready.trip.id, providerPlaceId),
      ),
    ]);

    expect(anonymous.data).toBeNull();
    expect(anonymous.error).not.toBeNull();
    expect(crossTrip.data).toBeNull();
    expect(crossTrip.error?.message).toBe("trip_not_found");
    const stored = await ready.admin
      .from("destination_identities")
      .select("id")
      .eq("provider_place_id", providerPlaceId);
    expect(stored.error).toBeNull();
    expect(stored.data).toEqual([]);
  });
});

function providerId(runId: string, suffix: string): string {
  return `provider-reuse:${runId}:${suffix}`;
}

function googleIdentityArgs(
  tripId: string,
  providerPlaceId: string,
  rawLabel = GOOGLE_LABEL,
) {
  return {
    p_trip_id: tripId,
    p_city_id: null,
    p_country_iso2: GOOGLE_COUNTRY,
    p_provider_place_id: providerPlaceId,
    p_raw_label: rawLabel,
    p_manual_timezone: GOOGLE_TIMEZONE,
    p_resolution_source: "google_place",
  };
}

async function confirmGoogleIdentity(
  actor: GlobalTripActor,
  tripId: string,
  providerPlaceId: string,
): Promise<string> {
  const result = await actor.client.rpc(
    "confirm_destination_identity",
    googleIdentityArgs(tripId, providerPlaceId),
  );
  expect(result.error).toBeNull();
  if (typeof result.data !== "string") {
    throw new TypeError("provider_identity_uuid_missing");
  }
  return uuidSchema.parse(result.data);
}

async function readIdentity(
  admin: SupabaseClient,
  providerPlaceId: string,
): Promise<DestinationIdentityRow> {
  const result = await admin
    .from("destination_identities")
    .select(identityColumns)
    .eq("provider_place_id", providerPlaceId)
    .single();
  expect(result.error).toBeNull();
  return destinationIdentityRowSchema.parse(result.data);
}
