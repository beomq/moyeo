import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture } from "./global_trip_test_support";

const fixture = new GlobalTripFixture();
const tokyo = { country_iso2: "JP", timezone: "Asia/Tokyo" };
const stops = Array.from({ length: 1001 }, (_, n) => ({ ...tokyo, raw_label: `stop-${n}` }));
const row = z.object({
  id: z.uuid(), journey_id: z.uuid(), country_iso2: z.string(),
  city_name: z.string(), city_id_snapshot: z.uuid().nullable(), timezone: z.string().nullable(),
});

function manual(destinations: readonly unknown[]) {
  return {
    p_title: "初夏の旅", p_date_precision: "unknown", p_start_date: null, p_end_date: null,
    p_destinations: destinations, p_idempotency_key: crypto.randomUUID(),
  };
}

async function page(journey: string, after: string | null = null) {
  const { data, error } = await fixture.ready().owner.client.rpc("list_my_visit_destinations", {
    p_journey_id: journey, p_after_id: after, p_limit: 1000,
  });
  expect(error).toBeNull();
  return row.array().parse(data);
}

async function readAll(journey: string, expected: readonly (typeof stops)[number][]) {
  const first = await page(journey);
  expect(first).toHaveLength(1000);
  const last = await page(journey, first.at(-1)?.id);
  expect(last).toHaveLength(1);
  const rows = [...first, ...last];
  expect(new Set(rows.map(r => r.id)).size).toBe(1001);
  expect(rows.map(({ id: _, ...snapshot }) => snapshot)).toEqual(
    expected.map(stop => ({
      journey_id: journey, country_iso2: stop.country_iso2, city_id_snapshot: null,
      city_name: stop.raw_label, timezone: stop.timezone.trim(),
    })),
  );
  return rows;
}

describe("personal visit timezones", () => {
  beforeAll(() => fixture.initialize(), 60_000);
  afterAll(async () => {
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("saves 1001 explicit zones, retries, edits and rolls back a final unknown zone", async () => {
    const { client } = fixture.ready().owner;
    const request = manual(stops);
    const created = await client.rpc("create_manual_visit", request);
    expect(created.error).toBeNull();
    const journey = z.uuid().parse(created.data);
    const original = await readAll(journey, stops);
    const retry = await client.rpc("create_manual_visit", request);
    expect(retry.error).toBeNull();
    expect(retry.data).toBe(journey);
    expect(await readAll(journey, stops)).toEqual(original);

    const reversed = [...stops].reverse();
    const mixed = reversed.map((stop, n) => ({
      ...stop, timezone: n % 2 === 0 ? " Asia/Seoul " : "Asia/Tokyo",
    }));
    for (const items of [reversed, mixed]) {
      const updated = await client.rpc("update_my_visit", {
        ...manual(items), p_journey_id: journey,
      });
      expect(updated.error).toBeNull();
      expect(updated.data).toBe(journey);
      const saved = await readAll(journey, items);
      const invalid = await client.rpc("update_my_visit", {
        ...manual([...items.slice(0, -1), { ...tokyo, timezone: "Asia/Not_A_City" }]),
        p_journey_id: journey, p_title: "rejected",
      });
      expect(invalid.error).toMatchObject({ code: "P0001", message: "unknown_timezone" });
      expect(invalid.data).toBeNull();
      expect(await readAll(journey, items)).toEqual(saved);
      const header = await client.from("personal_visit_journeys").select("title").eq("id", journey);
      expect(header.error).toBeNull();
      expect(header.data).toEqual([{ title: request.p_title }]);
    }
  });

  it("keeps shape, whitespace, exact-name and first-error semantics", async () => {
    const { client } = fixture.ready().owner;
    const unknown = { ...tokyo, timezone: "asia/tokyo" };
    const blank = { ...tokyo, timezone: " " };
    for (const [items, message] of [
      [[{ ...tokyo, timezone: null }], "visit_destination_shape_invalid"],
      [[tokyo, { ...tokyo, timezone: 9 }], "visit_destination_shape_invalid"],
      [[blank, unknown], "visit_timezone_invalid"],
      [[unknown, blank], "unknown_timezone"],
      [[{ ...unknown, raw_label: " " }], "visit_raw_label_invalid"],
      [[{ ...unknown, city_id: crypto.randomUUID() }], "unknown_timezone"],
    ] as const) {
      const request = manual(items);
      const result = await client.rpc("create_manual_visit", request);
      expect(result.error).toMatchObject({ code: "P0001", message });
      expect(result.data).toBeNull();
      const stored = await client.from("personal_visit_journeys").select("id")
        .eq("idempotency_key", request.p_idempotency_key);
      expect(stored.error).toBeNull();
      expect(stored.data).toEqual([]);
    }
  });
});
