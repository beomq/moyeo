import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { PostgrestError } from "@supabase/supabase-js";
import { GlobalTripFixture } from "./global_trip_test_support";

type RpcResult<T> = { readonly data: T | null; readonly error: PostgrestError | null };
type City = { readonly city_id: string; readonly country_iso2: string; readonly name: string };
type QuickRow = { readonly city_id: string; readonly undated_visit_count: number };
type Summary = {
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
    readonly cityName: string | null;
    readonly latitude: number | null;
    readonly longitude: number | null;
    readonly visitCount: number;
  }[];
};

const fixture = new GlobalTripFixture();
let tokyo: City;
let osaka: City;

function data<T>(result: RpcResult<T>): T {
  expect(result.error).toBeNull();
  if (result.data === null) throw new TypeError("quick_visit_data_missing");
  return result.data;
}

async function city(country: string, name: string): Promise<City> {
  const result = await fixture.ready().owner.client.from("city_catalog")
    .select("city_id,country_iso2,name").eq("country_iso2", country).eq("name", name).single<City>();
  return data(result);
}

async function quickRows(): Promise<readonly QuickRow[]> {
  const result = await fixture.ready().owner.client.from("personal_quick_city_visits")
    .select("city_id,undated_visit_count").order("city_id");
  return data(result);
}

function add(rows: readonly { readonly city_id: string; readonly visit_count: number }[], key: string) {
  return fixture.ready().owner.client.rpc("add_my_quick_city_visits", {
    p_rows: rows,
    p_idempotency_key: key,
  });
}

describe("personal quick city visits", () => {
  beforeAll(async () => {
    await fixture.initialize();
    tokyo = await city("JP", "Tokyo");
    osaka = await city("JP", "Osaka");
  }, 60_000);

  afterAll(async () => {
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("atomically adds repeatable canonical-city rows and replays one bulk mutation", async () => {
    const key = crypto.randomUUID();
    const payload = [
      { city_id: tokyo.city_id, visit_count: 2 },
      { city_id: osaka.city_id, visit_count: 3 },
    ];
    const first = data<readonly { cityId: string; undatedVisitCount: number }[]>(await add(payload, key));
    const retry = data<readonly { cityId: string; undatedVisitCount: number }[]>(await add(payload, key));
    expect(retry).toEqual(first);
    expect(await quickRows()).toEqual([
      { city_id: osaka.city_id, undated_visit_count: 3 },
      { city_id: tokyo.city_id, undated_visit_count: 2 },
    ].sort((a, b) => a.city_id.localeCompare(b.city_id)));
    const mobileRead = await fixture.ready().owner.client
      .from("personal_quick_city_visits")
      .select("city_id,undated_visit_count,created_at,updated_at,city_catalog(country_iso2,name,timezone)")
      .eq("city_id", tokyo.city_id)
      .single();
    expect(mobileRead.error).toBeNull();
    expect(mobileRead.data?.city_catalog).toMatchObject({
      country_iso2: "JP",
      name: "Tokyo",
      timezone: "Asia/Tokyo",
    });
    const localized = data<readonly { city_id: string; city_name: string }[]>(
      await fixture.ready().owner.client.rpc("list_my_quick_city_visits"),
    );
    expect(localized.find((row) => row.city_id === tokyo.city_id)?.city_name).toBe("도쿄");

    const conflict = await add([{ city_id: tokyo.city_id, visit_count: 1 }], key);
    expect(conflict.error?.message).toContain("idempotency_conflict");
  });

  it("serializes concurrent retries to one additive effect", async () => {
    const before = (await quickRows()).find((row) => row.city_id === tokyo.city_id)!.undated_visit_count;
    const key = crypto.randomUUID();
    const payload = [{ city_id: tokyo.city_id, visit_count: 2 }];
    const [first, second] = await Promise.all([add(payload, key), add(payload, key)]);
    expect(first.error).toBeNull();
    expect(second.error).toBeNull();
    expect(second.data).toEqual(first.data);
    const after = (await quickRows()).find((row) => row.city_id === tokyo.city_id)!.undated_visit_count;
    expect(after).toBe(before + 2);
  });

  it("rolls the entire bulk call back when one row is invalid", async () => {
    const before = await quickRows();
    const result = await add([
      { city_id: tokyo.city_id, visit_count: 1 },
      { city_id: crypto.randomUUID(), visit_count: 1 },
    ], crypto.randomUUID());
    expect(result.error?.message).toContain("visit_city_not_found");
    expect(await quickRows()).toEqual(before);
  });

  it("converts one quick count to one dated journey atomically and rejects underflow", async () => {
    const { owner } = fixture.ready();
    await data(await owner.client.rpc("set_my_quick_city_visit_count", {
      p_city_id: osaka.city_id,
      p_undated_visit_count: 1,
      p_idempotency_key: crypto.randomUUID(),
    }));
    const key = crypto.randomUUID();
    const params = {
      p_city_id: osaka.city_id,
      p_title: null,
      p_date_precision: "month",
      p_start_date: "2024-02-01",
      p_end_date: "2024-02-29",
      p_idempotency_key: key,
    };
    const first = data<string>(await owner.client.rpc("convert_my_quick_city_visit", params));
    const retry = data<string>(await owner.client.rpc("convert_my_quick_city_visit", params));
    expect(retry).toBe(first);
    expect((await quickRows()).some((row) => row.city_id === osaka.city_id)).toBeFalse();
    const journey = await owner.client.from("personal_visit_journeys")
      .select("id,date_precision,start_date,end_date").eq("id", first).single();
    expect(journey.error).toBeNull();
    expect(journey.data).toEqual({ id: first, date_precision: "month", start_date: "2024-02-01", end_date: "2024-02-29" });

    const underflow = await owner.client.rpc("convert_my_quick_city_visit", {
      ...params,
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(underflow.error?.message).toContain("quick_visit_underflow");
  });

  it("serializes competing conversions, rolls back invalid dates, and enforces ownership", async () => {
    const { outsider, owner, runId } = fixture.ready();
    await data(await owner.client.rpc("set_my_quick_city_visit_count", {
      p_city_id: osaka.city_id,
      p_undated_visit_count: 1,
      p_idempotency_key: crypto.randomUUID(),
    }));
    const title = `${runId}-competing-conversion`;
    const base = {
      p_city_id: osaka.city_id,
      p_title: title,
      p_date_precision: "day",
      p_start_date: "2024-04-01",
      p_end_date: "2024-04-02",
    };
    const [first, second] = await Promise.all([
      owner.client.rpc("convert_my_quick_city_visit", { ...base, p_idempotency_key: crypto.randomUUID() }),
      owner.client.rpc("convert_my_quick_city_visit", { ...base, p_idempotency_key: crypto.randomUUID() }),
    ]);
    expect([first, second].filter((result) => result.error === null)).toHaveLength(1);
    expect([first, second].filter((result) => result.error?.message.includes("quick_visit_underflow"))).toHaveLength(1);
    const created = await owner.client.from("personal_visit_journeys")
      .select("id", { count: "exact", head: true }).eq("title", title);
    expect(created.error).toBeNull();
    expect(created.count).toBe(1);

    await data(await owner.client.rpc("set_my_quick_city_visit_count", {
      p_city_id: osaka.city_id,
      p_undated_visit_count: 1,
      p_idempotency_key: crypto.randomUUID(),
    }));
    const invalid = await owner.client.rpc("convert_my_quick_city_visit", {
      ...base,
      p_start_date: "2999-01-01",
      p_end_date: "2999-01-01",
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(invalid.error?.message).toContain("visit_future_date_invalid");
    expect((await quickRows()).find((row) => row.city_id === osaka.city_id)?.undated_visit_count).toBe(1);
    const forbidden = await outsider.client.rpc("convert_my_quick_city_visit", {
      ...base,
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(forbidden.error?.message).toContain("quick_visit_underflow");
  });

  it("counts only detailed journeys globally, combines quick and distinct detailed city visits, and treats quick countries as visited", async () => {
    const { owner } = fixture.ready();
    const before = data<Summary>(await owner.client.rpc("get_my_visit_summary"));
    const manualJourneyId = data<string>(await owner.client.rpc("create_manual_visit", {
      p_title: null,
      p_date_precision: "day",
      p_start_date: "2024-03-01",
      p_end_date: "2024-03-02",
      p_destinations: [{ country_iso2: "JP", city_id: tokyo.city_id }],
      p_idempotency_key: crypto.randomUUID(),
    }));
    const after = data<Summary>(await owner.client.rpc("get_my_visit_summary"));
    const quickTokyo = (await quickRows()).find((row) => row.city_id === tokyo.city_id)!.undated_visit_count;
    expect(after.journeyCount).toBe(before.journeyCount + 1);
    const tokyoSummary = after.cities.find((row) => row.cityId === tokyo.city_id);
    expect(tokyoSummary?.visitCount).toBe(quickTokyo + 1);
    expect(tokyoSummary?.cityName).toBe("도쿄");
    expect(typeof tokyoSummary?.latitude).toBe("number");
    expect(typeof tokyoSummary?.longitude).toBe("number");

    const stored = await owner.client.from("personal_visit_destinations")
      .select("city_name").eq("journey_id", manualJourneyId).single();
    expect(stored.error).toBeNull();
    expect(stored.data?.city_name).toBe("Tokyo");
    const projected = data<readonly { city_id_snapshot: string; city_name: string }[]>(
      await owner.client.rpc("list_my_visit_destinations", {
        p_journey_id: null,
        p_after_id: null,
        p_limit: 1000,
      }),
    );
    expect(projected.find((row) => row.city_id_snapshot === tokyo.city_id)?.city_name).toBe("도쿄");

    const countryBefore = before.countries.find((row) => row.countryIso2 === "JP")?.visitCount ?? 0;
    expect(after.countries.find((row) => row.countryIso2 === "JP")?.visitCount).toBe(countryBefore + 1);
  });

  it("validates day, leap-month, year, unknown legacy, and future-date policy", async () => {
    const { owner } = fixture.ready();
    const valid = [
      ["day", "2024-02-29", "2024-02-29"],
      ["month", "2024-02-01", "2024-02-29"],
      ["year", "2024-01-01", "2024-12-31"],
      ["unknown", null, null],
    ] as const;
    for (const [precision, start, end] of valid) {
      const result = await owner.client.rpc("create_manual_visit", {
        p_title: null,
        p_date_precision: precision,
        p_start_date: start,
        p_end_date: end,
        p_destinations: [{ country_iso2: "JP", city_id: tokyo.city_id }],
        p_idempotency_key: crypto.randomUUID(),
      });
      expect(result.error).toBeNull();
    }
    const invalidLeap = await owner.client.rpc("create_manual_visit", {
      p_title: null, p_date_precision: "day", p_start_date: "2023-02-29", p_end_date: "2023-02-29",
      p_destinations: [{ country_iso2: "JP", city_id: tokyo.city_id }], p_idempotency_key: crypto.randomUUID(),
    });
    expect(invalidLeap.error).not.toBeNull();
    const future = await owner.client.rpc("create_manual_visit", {
      p_title: null, p_date_precision: "day", p_start_date: "2999-01-01", p_end_date: "2999-01-01",
      p_destinations: [{ country_iso2: "JP", city_id: tokyo.city_id }], p_idempotency_key: crypto.randomUUID(),
    });
    expect(future.error?.message).toContain("visit_future_date_invalid");
  });

  it("marks a quick-only country visited without treating its count as country frequency", async () => {
    const { outsider } = fixture.ready();
    const result = await outsider.client.rpc("add_my_quick_city_visits", {
      p_rows: [{ city_id: tokyo.city_id, visit_count: 7 }],
      p_idempotency_key: crypto.randomUUID(),
    });
    expect(result.error).toBeNull();
    const summary = data<Summary>(await outsider.client.rpc("get_my_visit_summary"));
    expect(summary.journeyCount).toBe(0);
    expect(summary.countries).toContainEqual({
      countryIso2: "JP",
      visitCount: 1,
      detailedJourneyCount: 0,
      hasLegacyQuickVisits: true,
    });
    expect(summary.cities).toContainEqual({
      cityId: tokyo.city_id,
      countryIso2: "JP",
      cityName: "도쿄",
      latitude: expect.any(Number),
      longitude: expect.any(Number),
      visitCount: 7,
    });
  });

  it("keeps quick rows owner-only and denies anonymous and direct writes", async () => {
    const { anonymous, outsider, owner } = fixture.ready();
    expect(data<readonly QuickRow[]>(await outsider.client.from("personal_quick_city_visits")
      .select("city_id").eq("city_id", osaka.city_id))).toEqual([]);
    const direct = await owner.client.from("personal_quick_city_visits").insert({
      owner_id: owner.id, city_id: osaka.city_id, undated_visit_count: 1,
    });
    expect(direct.error?.code).toBe("42501");
    const anonymousCall = await anonymous.rpc("add_my_quick_city_visits", {
      p_rows: [{ city_id: tokyo.city_id, visit_count: 1 }], p_idempotency_key: crypto.randomUUID(),
    });
    expect(anonymousCall.error).not.toBeNull();
  });
});
