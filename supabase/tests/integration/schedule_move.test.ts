import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture, LocalSqlSession, runLocalSql, waitForBlockedTransactions } from "./global_trip_test_support";

const fixture = new GlobalTripFixture();
const rpc = "move_trip_schedule";
const empty = { start_at: null, end_at: null, local_end_date: null };
const day = (n: number) => `2026-09-${String(n).padStart(2, "0")}`;

async function insert(date: string | null, order: number, fields: Readonly<Record<string, unknown>> = {}) {
  const { owner, trip } = fixture.ready();
  const id = crypto.randomUUID();
  const result = await owner.client.from("schedules").insert({
    id, trip_id: trip.id, title: "visit", created_by: owner.id, status: "confirmed",
    sort_order: order, local_start_date: date, timezone: date ? "Asia/Seoul" : null, ...fields,
  });
  expect(result.error).toBeNull();
  return id;
}

async function readRows() {
  const { admin, trip } = fixture.ready();
  const result = await admin.from("schedules").select("*").eq("trip_id", trip.id).order("id");
  expect(result.error).toBeNull();
  return z.array(z.object({ id: z.uuid() }).passthrough()).parse(result.data);
}

function move(id: string, from: string, to: string) {
  return {
    p_trip_id: fixture.ready().trip.id, p_schedule_id: id,
    p_expected_days: { [from]: { [id]: 8 }, [to]: {} },
    p_ordered_days: { [from]: [], [to]: [id] }, p_context: empty,
  };
}

describe("move_trip_schedule", () => {
  beforeAll(() => fixture.initialize(), 60_000);
  afterAll(async () => { expect(await fixture.cleanup()).toBe(0); }, 60_000);

  it("keeps RLS active for the RPC owner with only move columns writable", () => {
    const result = runLocalSql(`begin; set local role schedule_mover_20261221;
      select p.proowner = r.oid and not (r.rolsuper or r.rolbypassrls or r.rolcanlogin or r.rolinherit)
        and row_security_active('public.trips') and row_security_active('public.trip_members') and row_security_active('public.schedules')
        and not has_column_privilege('public.schedules','title','UPDATE')
        and not has_table_privilege('public.schedules','DELETE')
        and not has_schema_privilege('public','CREATE') and not pg_has_role('authenticated',r.oid,'MEMBER')
      from pg_proc p join pg_roles r on r.rolname=current_user
      where p.oid='public.move_trip_schedule(uuid,uuid,jsonb,jsonb,jsonb)'::regprocedure;
      rollback;`);
    expect(result).toEqual({ succeeded: true, output: "t" });
  });

  it("shift-both: editor moves 09–10, renumbers both days and preserves links", async () => {
    const { trip, owner, editor, viewer, admin } = fixture.ready();
    const context = { start_at: `${day(1)}T00:00:00Z`, end_at: `${day(1)}T01:00:00Z`, local_end_date: day(1) };
    const id = await insert(day(1), 8, {
      ...context, local_start_time: "09:00", local_end_time: "10:00", end_timezone: "Asia/Seoul",
    });
    const left = await insert(day(1), 9), right = await insert(day(2), 7);
    const wish = await insert(day(1), 6, { status: "wishlist" });
    const other = await insert(day(3), 10);
    const vote = { trip_id: trip.id, schedule_id: wish, user_id: viewer.id, vote: true };
    expect((await viewer.client.from("schedule_votes").insert(vote)).error).toBeNull();
    const expense = runLocalSql(`begin; set local request.jwt.claim.sub = '${owner.id}';
      select public.create_expense_v2('${trip.id}','${id}',null,'visit',100,'KRW',100,1,
        'same_currency',null,null,null,null,auth.uid(),current_date,null,'shared',
        array[auth.uid()],array[100::bigint],'schedule-link'); commit;`);
    expect(expense.succeeded).toBeTrue();
    const before = await readRows();
    const result = await editor.client.rpc(rpc, {
      ...move(id, day(1), day(2)),
      p_expected_days: { [day(1)]: { [id]: 8, [left]: 9 }, [day(2)]: { [right]: 7 } },
      p_ordered_days: { [day(1)]: [left], [day(2)]: [id, right] },
      p_context: { ...context, new_start_at: `${day(2)}T00:00:00Z`, new_end_at: `${day(2)}T01:00:00Z` },
    });
    expect(result.error).toBeNull();
    expect(result.data).toHaveLength(3);
    const after = await readRows();
    expect(after.find(row => row.id === id)).toMatchObject({
      local_start_date: day(2), local_end_date: day(2), sort_order: 1,
      start_at: `${day(2)}T00:00:00+00:00`, end_at: `${day(2)}T01:00:00+00:00`,
    });
    expect(after.find(row => row.id === left)?.sort_order).toBe(1);
    expect(after.find(row => row.id === right)?.sort_order).toBe(2);
    for (const unchanged of [wish, other]) {
      expect(after.find(row => row.id === unchanged)).toEqual(before.find(row => row.id === unchanged));
    }
    expect((await admin.from("schedule_votes").select("*").eq("schedule_id", wish).single()).data).toMatchObject(vote);
    expect((await admin.from("expenses").select("schedule_id").eq("id", z.uuid().parse(expense.output)).single()).data)
      .toEqual({ schedule_id: id });
  });

  it("shift-both: cross-border overnight movement into an empty day", async () => {
    const context = { start_at: `${day(4)}T14:00:00Z`, end_at: `${day(5)}T06:00:00Z`, local_end_date: day(5) };
    const id = await insert(day(4), 8, {
      ...context, local_start_time: "23:00", local_end_time: "02:00", end_timezone: "America/New_York",
    });
    const response = await fixture.ready().owner.client.rpc(rpc, {
      ...move(id, day(4), day(5)),
      p_context: { ...context, new_start_at: `${day(5)}T14:00Z`, new_end_at: `${day(6)}T06:00Z` },
    });
    expect(response.error).toBeNull();
    expect((await readRows()).find(row => row.id === id)).toMatchObject({
      local_start_date: day(5), local_end_date: day(6), timezone: "Asia/Seoul",
      end_timezone: "America/New_York", local_start_time: "23:00:00", local_end_time: "02:00:00",
    });
  });

  it("shift-both: legacy UTC instants both advance without a civil backfill", async () => {
    const context = { ...empty, start_at: `${day(7)}T23:00Z`, end_at: `${day(8)}T05:00Z` };
    const id = await insert(null, 8, context);
    const result = await fixture.ready().owner.client.rpc(rpc, { ...move(id, day(7), day(8)), p_context: context });
    expect(result.error).toBeNull();
    expect((await readRows()).find(row => row.id === id)).toMatchObject({
      start_at: `${day(8)}T23:00:00+00:00`, end_at: `${day(9)}T05:00:00+00:00`, local_start_date: null,
    });
  });

  it("shift-both: a legacy item before 09:00 moves by its Korean day when the caller counts so", async () => {
    const context = { ...empty, start_at: `${day(22)}T22:00Z`, end_at: `${day(22)}T23:00Z` };
    const id = await insert(null, 8, context);
    const args = move(id, day(23), day(24));
    const { owner } = fixture.ready();
    const before = await readRows();
    expect((await owner.client.rpc(rpc, { ...args, p_context: context })).error?.message).toBe("schedule_move_stale");
    const unknown = { ...context, legacy_timezone: "America/New_York" };
    expect((await owner.client.rpc(rpc, { ...args, p_context: unknown })).error?.message).toBe("schedule_move_invalid");
    expect(await readRows()).toEqual(before);
    const result = await owner.client.rpc(rpc, { ...args, p_context: { ...context, legacy_timezone: "Asia/Seoul" } });
    expect(result.error).toBeNull();
    expect((await readRows()).find(row => row.id === id)).toMatchObject({
      start_at: `${day(23)}T22:00:00+00:00`, end_at: `${day(23)}T23:00:00+00:00`, local_start_date: null,
    });
  });

  for (const [mode, middleDay] of [["UTC", 25], ["Asia/Seoul", 29]] as const) {
    it(`${mode} client creates, lists and moves early and untimed schedules over HTTP`, async () => {
      const { owner, viewer, trip } = fixture.ready();
      const middle = day(middleDay);
      const previous = day(middleDay - 1);
      const next = day(middleDay + 1);
      const early = crypto.randomUUID(), ten = crypto.randomUUID(), untimed = crypto.randomUUID();
      const rows = [
        { id: early, title: "early", sort_order: 8, start_at: `${middle}T07:00:00+09:00` },
        { id: ten, title: "ten", sort_order: 9, start_at: `${middle}T10:00:00+09:00` },
        { id: untimed, title: "untimed", sort_order: 10, start_at: `${next}T00:00:00+09:00` },
      ];
      const created = await owner.client.from("schedules").insert(rows.map(row => ({
        ...row, trip_id: trip.id, created_by: owner.id, status: "confirmed",
        end_at: row.start_at, description: "", place_id: null,
      })));
      expect(created.error).toBeNull();

      const read = () => owner.client.from("schedules")
        .select("id,sort_order,start_at,end_at,local_start_date")
        .eq("trip_id", trip.id).in("id", [early, ten, untimed]).order("sort_order");
      const before = await read();
      expect(before.error).toBeNull();
      expect(before.data?.map(row => [row.id, new Date(row.start_at).toISOString(), row.local_start_date])).toEqual([
        [early, `${previous}T22:00:00.000Z`, null],
        [ten, `${middle}T01:00:00.000Z`, null],
        [untimed, `${middle}T15:00:00.000Z`, null],
      ]);

      const old = mode === "UTC";
      const from = old ? previous : middle;
      const to = old ? middle : next;
      const payload = {
        ...move(early, from, to),
        p_expected_days: old
          ? { [from]: { [early]: 8 }, [to]: { [ten]: 9, [untimed]: 10 } }
          : { [from]: { [early]: 8, [ten]: 9 }, [to]: { [untimed]: 10 } },
        p_ordered_days: old ? { [from]: [], [to]: [early, ten, untimed] }
          : { [from]: [ten], [to]: [early, untimed] },
        p_context: {
          ...empty, start_at: `${previous}T22:00:00Z`, end_at: `${previous}T22:00:00Z`,
          ...(old ? {} : { legacy_timezone: mode }),
        },
      };
      expect((await viewer.client.rpc(rpc, payload)).error?.code).toBe("42501");
      expect((await read()).data).toEqual(before.data);

      const moved = await owner.client.rpc(rpc, payload);
      expect(moved.error).toBeNull();
      expect(moved.data).toHaveLength(3);
      const after = await read();
      expect(after.error).toBeNull();
      const byId = new Map(after.data?.map(row => [row.id, row]));
      for (const [id, order, instant] of [
        [early, 1, `${middle}T22:00:00.000Z`],
        [ten, old ? 2 : 1, `${middle}T01:00:00.000Z`],
        [untimed, old ? 3 : 2, `${middle}T15:00:00.000Z`],
      ] as const) {
        const actual = byId.get(id);
        if (actual === undefined) throw new Error(`Missing schedule ${id}`);
        expect(actual.sort_order).toBe(order);
        expect(new Date(actual.start_at).toISOString()).toBe(instant);
        expect(new Date(actual.end_at).toISOString()).toBe(instant);
        expect(actual.local_start_date).toBeNull();
      }
    });
  }

  for (const [date, order, changed] of [[day(10), 8, false], [null, 8, false],
    [day(20), 8.5, false], [day(21), 8.5, true]] as const) {
    it(changed ? "no-half-order: same-day 8.5 → 8.6 is stale" :
      `shift-both: same-day ${date ?? "undated"} fresh ${order} has no synthetic instant`, async () => {
      const key = date ?? "undated";
      const a = await insert(date, order), b = await insert(date, 9);
      const loaded = (await readRows()).find(row => row.id === a)?.sort_order;
      expect(loaded).toBe(order);
      const args = { ...move(a, key, key), p_expected_days: { [key]: { [a]: loaded, [b]: 9 } },
        p_ordered_days: { [key]: [b, a] } };
      const { owner, editor } = fixture.ready();
      if (changed) {
        expect((await owner.client.from("schedules").update({ sort_order: 8.6 }).eq("id", a)).error).toBeNull();
        const before = await readRows();
        expect(before.find(row => row.id === a)?.sort_order).toBe(8.6);
        expect((await editor.client.rpc(rpc, args)).error?.message).toBe("schedule_move_stale");
        expect(await readRows()).toEqual(before);
        return;
      }
      expect((await owner.client.rpc(rpc, args)).error).toBeNull();
      const rows = await readRows();
      expect(rows.find(row => row.id === b)).toMatchObject({ ...empty, sort_order: 1 });
      expect(rows.find(row => row.id === a)).toMatchObject({ ...empty, sort_order: 2, local_start_date: date });
    });
  }

  it("no-half-order: rejects malformed sets, foreign IDs, unauthorized callers and stale order", async () => {
    const { owner, outsider, outsiderTrip, viewer, admin, anonymous } = fixture.ready();
    const id = await insert(day(11), 8);
    const foreign = crypto.randomUUID();
    expect((await outsider.client.from("schedules").insert({
      id: foreign, trip_id: outsiderTrip.id, title: "foreign", created_by: outsider.id, sort_order: 8,
    })).error).toBeNull();
    const args = move(id, day(11), day(12));
    const before = await readRows();
    for (const client of [anonymous, admin, viewer.client, outsider.client]) {
      expect((await client.rpc(rpc, args)).error?.code).toBe("42501");
    }
    for (const patch of [
      { p_schedule_id: foreign }, { p_context: {} }, { p_expected_days: {} },
      { p_expected_days: { [day(11)]: { [id]: 1 }, [day(12)]: {} } },
      { p_ordered_days: { [day(11)]: [], [day(12)]: [id, id] } },
      { p_ordered_days: { [day(11)]: [], [day(12)]: [id, foreign] } },
      move(id, day(11), "undated"), move(id, day(11), "2026-02-30"),
    ]) {
      expect((await owner.client.rpc(rpc, { ...args, ...patch })).error).not.toBeNull();
    }
    expect(await readRows()).toEqual(before);
  });

  it("no-half-order: DST gap rejects an instant normalized to 03:30", async () => {
    const start = "2026-03-07T07:30Z";
    const id = await insert("2026-03-07", 8, {
      local_start_time: "02:30", timezone: "America/New_York", start_at: start,
    });
    const before = await readRows();
    const result = await fixture.ready().owner.client.rpc(rpc, {
      ...move(id, "2026-03-07", "2026-03-08"),
      p_context: { ...empty, start_at: start, new_start_at: "2026-03-08T07:30Z" },
    });
    expect(result.error?.message).toBe("schedule_start_instant_mismatch");
    expect(await readRows()).toEqual(before);
  });

  it("no-half-order: second updated row fails and rolls back both", async () => {
    const id = await insert(day(13), 8);
    const b = await insert(day(14), 7);
    const before = await readRows();
    expect(runLocalSql(`begin;
      create function private.qa_move_fail() returns trigger language plpgsql as $$
      begin
        if current_setting('qa.first_move', true) = 'yes' then raise exception 'second_move'; end if;
        perform set_config('qa.first_move','yes',true); return new;
      end $$;
      create trigger qa_move_fail before update on public.schedules for each row
        when (old.id in ('${id}', '${b}')) execute function private.qa_move_fail(); commit;`).succeeded).toBeTrue();
    try {
      const result = await fixture.ready().owner.client.rpc(rpc, {
        ...move(id, day(13), day(14)),
        p_expected_days: { [day(13)]: { [id]: 8 }, [day(14)]: { [b]: 7 } },
        p_ordered_days: { [day(13)]: [], [day(14)]: [b, id] },
      });
      expect(result.error?.message).toBe("second_move");
      expect(await readRows()).toEqual(before);
    } finally {
      expect(runLocalSql("drop trigger qa_move_fail on public.schedules; drop function private.qa_move_fail();").succeeded).toBeTrue();
    }
  });

  it("no-half-order: valid wall times cannot reverse on a DST boundary", async () => {
    const context = { start_at: "2027-03-13T09:00Z", end_at: "2027-03-13T09:30Z", local_end_date: "2027-03-13" };
    const id = await insert("2027-03-13", 8, {
      ...context, local_start_time: "18:00", local_end_time: "04:30", end_timezone: "America/New_York",
    });
    const before = await readRows();
    const result = await fixture.ready().owner.client.rpc(rpc, {
      ...move(id, "2027-03-13", "2027-03-14"),
      p_context: { ...context, new_start_at: "2027-03-14T09:00Z", new_end_at: "2027-03-14T08:30Z" },
    });
    expect(result.error?.message).toBe("schedule_arrival_before_departure");
    expect(await readRows()).toEqual(before);
  });

  it("no-half-order: competing editors serialize and only one all-day move commits", async () => {
    const { trip, owner, editor } = fixture.ready();
    const id = await insert(day(15), 8);
    const lock = await LocalSqlSession.open();
    const requests = async () => {
      try {
        await lock.send(`begin; select 'pid='||pg_backend_pid() from public.trips where id='${trip.id}' for update;`);
        const pid = (await lock.waitFor(/pid=(\d+)/)).match[1];
        const pending = Promise.all([
          owner.client.rpc(rpc, move(id, day(15), day(16))),
          editor.client.rpc(rpc, move(id, day(15), day(17))),
        ]);
        expect(await waitForBlockedTransactions(Number(pid), 1)).toHaveLength(1);
        return pending;
      } finally {
        await lock.close();
      }
    };
    const results = await requests();
    expect(results.map(r => r.error?.message ?? "saved").sort()).toEqual(["saved", "schedule_move_stale"]);
    expect((await readRows()).find(row => row.id === id)).toMatchObject({
      ...empty, local_start_date: results[0].error ? day(17) : day(16), sort_order: 1,
    });
  });

  it("no-half-order: editor session loses write access after demotion", async () => {
    const { admin, editor, trip } = fixture.ready();
    const id = await insert(day(18), 8);
    const before = await readRows();
    const setRole = async (role: "editor" | "viewer") => {
      const change = await admin.from("trip_members").update({ role })
        .eq("trip_id", trip.id).eq("user_id", editor.id).select("role").single();
      expect(change.data).toEqual({ role });
    };
    await setRole("viewer");
    try {
      const denied = await editor.client.rpc(rpc, move(id, day(18), day(19)));
      expect(denied.error?.code).toBe("42501");
      expect(await readRows()).toEqual(before);
    } finally {
      await setRole("editor");
    }
  });
});
