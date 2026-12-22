import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture, runLocalSql } from "./global_trip_test_support";

const fixture = new GlobalTripFixture();
const list = "list_my_visit_destinations";
const city = z.object({ city_id: z.uuid(), country_iso2: z.string(), name: z.string() });
const stop = z.object({
  id: z.uuid(), journey_id: z.uuid(), city_id_snapshot: z.uuid().nullable(),
  country_iso2: z.string(), city_name: z.string().nullable(), timezone: z.string().nullable(),
});
type Input = {
  readonly country_iso2: string;
  readonly city_id?: string;
  readonly raw_label?: string;
  readonly timezone?: string;
};

function data(result: { readonly data: unknown; readonly error: unknown }) {
  expect(result.error).toBeNull();
  return result.data;
}

async function search(name: string) {
  const result = await fixture.ready().owner.client.rpc("discover_destinations", { p_query: name });
  return z.object({ rows: city.array() }).parse(data(result)).rows
    .filter(row => row.name === name)
    .map(({ country_iso2, city_id }) => ({ country_iso2, city_id }));
}

function manual(destinations: readonly Input[]) {
  return {
    p_title: "初夏の旅", p_date_precision: "unknown", p_start_date: null, p_end_date: null,
    p_destinations: destinations, p_idempotency_key: crypto.randomUUID(),
  };
}

async function page(journey: string | null, after: string | null = null, limit = 1000) {
  const result = await fixture.ready().owner.client.rpc(list, {
    p_journey_id: journey, p_after_id: after, p_limit: limit,
  });
  return stop.array().parse(data(result));
}

describe("personal visit selection persistence", () => {
  let route: readonly { readonly city_id: string; readonly country_iso2: string }[];

  beforeAll(async () => {
    await fixture.initialize();
    route = (await Promise.all(["도쿄", "유후인", "서울"].map(search))).flat();
    expect(route.map(row => row.country_iso2)).toEqual(["JP", "JP", "KR"]);
  }, 60_000);

  afterAll(async () => {
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("reopens Tokyo, Yufuin, Seoul and ambiguous snapshots in submitted order after edits", async () => {
    const { owner } = fixture.ready();
    const sameName = await search("고성군");
    expect(new Set(sameName.map(row => row.city_id)).size).toBe(2);
    const items = [
      ...route, { country_iso2: "JP", timezone: "Asia/Tokyo" },
      { country_iso2: "JP", raw_label: "도쿄", timezone: "Asia/Tokyo" }, ...sameName,
    ];
    const request = manual(items);
    const id = z.uuid().parse(data(await owner.client.rpc("create_manual_visit", request)));
    const initial = await page(id);
    const ids = [...route.map(row => row.city_id), null, null, ...sameName.map(row => row.city_id)];
    expect(initial.map(row => row.city_id_snapshot)).toEqual(ids);
    expect(initial.map(row => row.city_name)).toEqual(["도쿄", "유후인", "서울", null, "도쿄", "고성군", "고성군"]);
    expect(initial.map(row => row.timezone)).toEqual([
      "Asia/Tokyo", "Asia/Tokyo", "Asia/Seoul", "Asia/Tokyo", "Asia/Tokyo", "Asia/Seoul", "Asia/Seoul",
    ]);
    expect(data(await owner.client.rpc("create_manual_visit", {
      ...request, p_destinations: [...items].reverse(),
    }))).toBe(id);
    expect(await page(id)).toEqual(initial);

    for (const reverse of [false, true]) {
      const input = reverse ? [...items].reverse() : items;
      expect(data(await owner.client.rpc("update_my_visit", {
        ...manual(input), p_journey_id: id,
      }))).toBe(id);
      const expected = reverse ? [...initial].reverse() : initial;
      expect((await page(id)).map(({ id: _, ...row }) => row))
        .toEqual(expected.map(({ id: _, ...row }) => row));
    }
    const stale = await owner.client.rpc(list, { p_journey_id: id, p_after_id: initial[0]?.id });
    expect(stale.error?.message).toBe("cursor_invalid");
  });

  it("continues a single journey past 1000 rows without changing global UUID paging", async () => {
    const { owner } = fixture.ready();
    const items = Array.from({ length: 1001 }, (_, n) => ({ country_iso2: "JP", raw_label: `stop-${n}` }));
    const id = z.uuid().parse(data(await owner.client.rpc("create_manual_visit", manual(items))));
    const first = await page(id);
    expect(first).toHaveLength(1000);
    const last = await page(id, first.at(-1)?.id);
    expect([...first, ...last].map(row => row.city_name)).toEqual(items.map(item => item.raw_label));
    const global = await page(null);
    expect(global).toHaveLength(1000);
    const all = [...global, ...await page(null, global.at(-1)?.id)];
    const keys = all.map(row => row.id);
    expect(keys).toEqual([...new Set(keys)].sort());
    expect(all.filter(row => row.journey_id === id).map(row => row.id))
      .toEqual([...first, ...last].map(row => row.id).sort());
  });

  for (const rpc of ["create_my_quick_visit_journey", "convert_my_legacy_quick_visits_to_journey"]) {
    it(`${rpc} preserves the first selection on a reverse-order retry`, async () => {
      const { owner } = fixture.ready();
      const ids = route.map(row => row.city_id).sort().reverse();
      if (rpc === "convert_my_legacy_quick_visits_to_journey") {
        for (const id of ids) {
          data(await owner.client.rpc("set_my_quick_city_visit_count", {
            p_city_id: id, p_undated_visit_count: 1, p_idempotency_key: crypto.randomUUID(),
          }));
        }
      }
      const key = crypto.randomUUID();
      const create = async (cities: readonly string[]) => z.uuid().parse(data(await owner.client.rpc(rpc, {
        p_city_ids: cities, p_idempotency_key: key,
      })));
      const journey = await create(ids);
      expect(await create([...ids].reverse())).toBe(journey);
      expect((await page(journey)).map(row => row.city_id_snapshot)).toEqual(ids);
    });
  }

  it("keeps separate bulk orders and rejects an anchor from the other group", async () => {
    const { owner } = fixture.ready();
    const groups = [route, [...route].reverse()];
    const args = {
      p_rows: groups.map(destinations => ({
        date_precision: "day", start_date: "2023-01-01", end_date: "2023-01-01", destinations,
      })),
      p_idempotency_key: crypto.randomUUID(),
    };
    const [a, b] = z.tuple([z.uuid(), z.uuid()]).parse(data(await owner.client.rpc("create_my_detailed_visits_bulk", args)));
    const rows = await page(a);
    expect([rows, await page(b)].map(group => group.map(row => row.city_id_snapshot)))
      .toEqual(groups.map(group => group.map(row => row.city_id)));
    const mixed = await owner.client.rpc(list, { p_journey_id: b, p_after_id: rows[0]?.id });
    expect(mixed.error?.message).toBe("cursor_invalid");
  });

  it("retains legacy UUID order and an unknown city snapshot without inventing a replacement", async () => {
    const { admin, owner } = fixture.ready();
    const id = crypto.randomUUID();
    const unknown = crypto.randomUUID();
    data(await admin.from("personal_visit_journeys").insert({
      id, owner_id: owner.id, date_precision: "unknown", idempotency_key: crypto.randomUUID(),
    }));
    const ids = [crypto.randomUUID(), crypto.randomUUID()].sort();
    data(await admin.from("personal_visit_destinations").insert([...ids].reverse().map(key => ({
      id: key, journey_id: id, country_iso2: "JP", visit_kind: "visited",
      city_id_snapshot: unknown, city_name: "옛 마을", timezone: "Asia/Tokyo",
    }))));
    const first = await page(id, null, 1);
    const rows = [...first, ...await page(id, first[0]?.id)];
    expect(rows.map(row => row.id)).toEqual(ids);
    expect(rows.map(row => row.city_id_snapshot)).toEqual([unknown, unknown]);
    expect(rows.map(row => row.city_name)).toEqual(["옛 마을", "옛 마을"]);
    const invalid = await owner.client.rpc("update_my_visit", {
      ...manual([...route, { country_iso2: "JP", city_id: unknown }]), p_journey_id: id,
    });
    expect(invalid.error?.message).toBe("visit_city_not_found");
    expect(await page(id)).toEqual(rows);
  });

  it("denies other actors, forged ordinals and direct writes without changing stored rows", async () => {
    const { owner, outsider, anonymous, admin } = fixture.ready();
    const id = z.uuid().parse(data(await owner.client.rpc("create_manual_visit", manual(route))));
    const before = await page(id);
    expect(data(await outsider.client.rpc(list, { p_journey_id: id }))).toEqual([]);
    for (const client of [anonymous, admin]) {
      expect((await client.rpc(list, { p_journey_id: id })).error?.code).toBe("42501");
    }
    const other = await outsider.client.rpc("update_my_visit", { ...manual(route), p_journey_id: id });
    expect(other.error?.message).toBe("personal_visit_not_found");
    const forged = await owner.client.rpc("update_my_visit", {
      ...manual(route), p_journey_id: id, p_destinations: [...route, { country_iso2: "JP", selection_ordinal: 1 }],
    });
    expect(forged.error?.message).toBe("visit_destination_shape_invalid");
    const direct = await owner.client.from("personal_visit_destinations")
      .update({ selection_ordinal: 9 }).eq("journey_id", id);
    expect(direct.error?.code).toBe("42501");
    expect(await page(id)).toEqual(before);
  });

  it("runs the reader with effective RLS on both personal tables and localized names", () => {
    const result = runLocalSql(`
      begin;
      set local role visit_selection_reader_20261221;
      select p.proowner = r.oid and not r.rolsuper and not r.rolbypassrls
        and not r.rolcanlogin and not r.rolinherit and p.prosecdef
        and row_security_active('public.personal_visit_journeys')
        and row_security_active('public.personal_visit_destinations')
        and row_security_active('public.curated_destination_catalog')
        and not has_table_privilege(current_user,'public.personal_visit_destinations','UPDATE')
      from pg_proc p cross join pg_roles r where r.rolname = current_user
        and p.oid = 'public.list_my_visit_destinations(uuid,uuid,integer)'::regprocedure;
      rollback;
    `);
    expect(result).toEqual({ succeeded: true, output: "t" });
  });
});
