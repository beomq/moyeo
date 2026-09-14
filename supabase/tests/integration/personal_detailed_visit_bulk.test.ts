import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { PostgrestError } from "@supabase/supabase-js";
import { GlobalTripFixture } from "./global_trip_test_support";

type RpcResult<T> = { readonly data: T | null; readonly error: PostgrestError | null };
type City = { readonly city_id: string; readonly country_iso2: string };

const fixture = new GlobalTripFixture();
let tokyo: City;
let osaka: City;

function data<T>(result: RpcResult<T>): T {
  expect(result.error).toBeNull();
  if (result.data === null) throw new TypeError("detailed_bulk_data_missing");
  return result.data;
}

function row(
  title: string,
  city: City,
  precision: "day" | "month" | "year",
  start: string,
  end: string,
  destinations = [{ country_iso2: city.country_iso2, city_id: city.city_id }],
) {
  return {
    title,
    date_precision: precision,
    start_date: start,
    end_date: end,
    destinations,
  };
}

function createBulk(rows: readonly ReturnType<typeof row>[], key: string) {
  return fixture.ready().owner.client.rpc("create_my_detailed_visits_bulk", {
    p_rows: rows,
    p_idempotency_key: key,
  });
}

async function countTitle(prefix: string): Promise<number> {
  const result = await fixture.ready().admin.from("personal_visit_journeys")
    .select("id", { count: "exact", head: true }).like("title", `${prefix}%`);
  expect(result.error).toBeNull();
  return result.count ?? 0;
}

describe("personal detailed visit bulk create", () => {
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

  it("creates multiple independently dated journeys in one atomic call and replays exactly", async () => {
    const marker = `${fixture.ready().runId}-bulk-main`;
    const rows = [
      row(`${marker}-day`, tokyo, "day", "2024-02-29", "2024-03-02", [
        { country_iso2: "JP", city_id: tokyo.city_id },
        { country_iso2: "JP", city_id: osaka.city_id },
      ]),
      row(`${marker}-month`, osaka, "month", "2023-06-01", "2023-06-30"),
      row(`${marker}-year`, tokyo, "year", "2022-01-01", "2022-12-31"),
    ];
    const key = crypto.randomUUID();
    const first = data<readonly string[]>(await createBulk(rows, key));
    const retry = data<readonly string[]>(await createBulk(rows, key));
    expect(first).toHaveLength(3);
    expect(retry).toEqual(first);
    expect(await countTitle(marker)).toBe(3);

    const destinations = await fixture.ready().owner.client
      .from("personal_visit_destinations").select("journey_id,city_id_snapshot")
      .in("journey_id", [...first]);
    expect(destinations.error).toBeNull();
    expect(destinations.data).toHaveLength(4);
    const conflict = await createBulk([rows[0]!], key);
    expect(conflict.error?.message).toContain("idempotency_conflict");
  });

  it("serializes concurrent retries to one set of journeys", async () => {
    const marker = `${fixture.ready().runId}-bulk-race`;
    const rows = [
      row(`${marker}-1`, tokyo, "day", "2021-01-01", "2021-01-02"),
      row(`${marker}-2`, osaka, "year", "2020-01-01", "2020-12-31"),
    ];
    const key = crypto.randomUUID();
    const [first, second] = await Promise.all([
      createBulk(rows, key),
      createBulk(rows, key),
    ]);
    expect(first.error).toBeNull();
    expect(second.error).toBeNull();
    expect(second.data).toEqual(first.data);
    expect(await countTitle(marker)).toBe(2);
  });

  it("rolls back every journey when any later row is invalid", async () => {
    const marker = `${fixture.ready().runId}-bulk-rollback`;
    const result = await createBulk([
      row(`${marker}-valid`, tokyo, "day", "2024-01-01", "2024-01-02"),
      row(`${marker}-future`, osaka, "day", "2999-01-01", "2999-01-02"),
    ], crypto.randomUUID());
    expect(result.error?.message).toContain("visit_future_date_invalid");
    expect(await countTitle(marker)).toBe(0);
  });

  it("accepts the current month and year while rejecting future periods and future days", async () => {
    const now = new Date();
    const year = now.getUTCFullYear();
    const month = now.getUTCMonth() + 1;
    const monthText = month.toString().padStart(2, "0");
    const monthEnd = new Date(Date.UTC(year, month, 0)).getUTCDate().toString().padStart(2, "0");
    const marker = `${fixture.ready().runId}-current-period`;
    const current = await createBulk([
      row(`${marker}-month`, tokyo, "month", `${year}-${monthText}-01`, `${year}-${monthText}-${monthEnd}`),
      row(`${marker}-year`, osaka, "year", `${year}-01-01`, `${year}-12-31`),
    ], crypto.randomUUID());
    expect(current.error).toBeNull();
    expect(current.data).toHaveLength(2);

    const futureYear = year + 1;
    const future = await createBulk([
      row(`${marker}-future-month`, tokyo, "month", `${futureYear}-01-01`, `${futureYear}-01-31`),
    ], crypto.randomUUID());
    expect(future.error?.message).toContain("visit_future_date_invalid");
    const tomorrow = new Date(Date.UTC(year, now.getUTCMonth(), now.getUTCDate() + 1));
    const tomorrowText = tomorrow.toISOString().slice(0, 10);
    const futureDay = await createBulk([
      row(`${marker}-future-day`, tokyo, "day", tomorrowText, tomorrowText),
    ], crypto.randomUUID());
    expect(futureDay.error?.message).toContain("visit_future_date_invalid");
  });

  it("rejects unknown precision, direct writes, outsiders, and anonymous callers", async () => {
    const { anonymous, outsider, owner, runId } = fixture.ready();
    const unknown = await owner.client.rpc("create_my_detailed_visits_bulk", {
      p_rows: [{
        title: `${runId}-unknown-denied`,
        date_precision: "unknown",
        start_date: "2024-01-01",
        end_date: "2024-01-01",
        destinations: [{ country_iso2: "JP", city_id: tokyo.city_id }],
      }],
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(unknown.error?.message).toContain("detailed_visit_date_required");
    const anonymousResult = await anonymous.rpc("create_my_detailed_visits_bulk", {
      p_rows: [row("anonymous", tokyo, "day", "2024-01-01", "2024-01-01")],
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(anonymousResult.error).not.toBeNull();
    const outsiderRows = await outsider.client.from("personal_visit_journeys")
      .select("id").like("title", `${runId}-bulk-main%`);
    expect(outsiderRows.error).toBeNull();
    expect(outsiderRows.data).toEqual([]);
    const direct = await owner.client.from("personal_visit_journeys").insert({
      owner_id: owner.id,
      title: "direct",
      date_precision: "day",
      start_date: "2024-01-01",
      end_date: "2024-01-01",
      idempotency_key: crypto.randomUUID(),
    });
    expect(direct.error?.code).toBe("42501");
  });
});
