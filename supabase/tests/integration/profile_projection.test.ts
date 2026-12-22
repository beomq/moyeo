import { afterEach, beforeEach, expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture, runLocalSql } from "./global_trip_test_support";

const rpc = "my_travel_stats_page";
const schema = z.strictObject({
	viewer_id: z.uuid(),
	next: z.uuid().nullable(),
	rows: z.array(z.strictObject({
		id: z.uuid(), title: z.string(), city: z.string().nullable(),
		base_currency: z.string(), exponent: z.int().min(0).max(4),
		spending: z.array(z.strictObject({
			title: z.string(), amount_minor: z.string().regex(/^\d+$/),
			legacy_amount: z.string().nullable(),
		})),
		companions: z.array(z.strictObject({
			id: z.uuid(), name: z.string().nullable(), avatar_url: z.string().nullable(),
		})),
	})).max(50),
});

let fixture: GlobalTripFixture;
beforeEach(async () => {
	fixture = new GlobalTripFixture();
	await fixture.initialize();
}, 60_000);
afterEach(async () => {
	expect(await fixture.cleanup()).toBe(0);
}, 60_000);

async function page(actor = fixture.ready().owner, after: string | null = null) {
	const response = await actor.client.rpc(rpc, { p_after_trip_id: after, p_limit: 50 });
	expect(response.error).toBeNull();
	const data = schema.parse(response.data);
	expect(data.viewer_id).toBe(actor.id);
	return data;
}

async function createTrips(count: number) {
	const { owner } = fixture.ready();
	const result = runLocalSql(`
		begin;
		set local request.jwt.claim.sub='${owner.id}';
		select public.create_trip_with_owner('동명 여행','2026-09-01','2026-09-30',
			'{"city":"도쿄","other":"not projected"}','USD','') from generate_series(1,${count});
		commit;`);
	expect(result.succeeded).toBeTrue();
	const ids = z.array(z.uuid()).length(count).parse(result.output.split("\n"));
	for (const id of ids) await fixture.trackTrip(id);
	return ids;
}

it("same-names: 20 and 51 accepted trips, exact UUID boundaries and display-only companions", async () => {
	const { trip, owner, editor, viewer, admin } = fixture.ready();
	const renamed = await admin.from("profiles").update({ name: "동행" })
		.in("id", [editor.id, viewer.id]).select("id");
	expect(renamed.data).toHaveLength(2);
	const ids = [trip.id, ...await createTrips(19)];
	const first = await page();
	expect(first.next).toBeNull();
	expect(first.rows.map(row => row.id)).toEqual(ids.sort());
	expect(first.rows.filter(row => row.city === "도쿄" && row.base_currency === "USD")).toHaveLength(19);
	const people = first.rows.find(row => row.id === trip.id)?.companions;
	expect(people?.map(person => person.id)).toEqual([viewer.id, editor.id].sort());
	expect(people?.map(person => person.name)).toEqual(["동행", "동행"]);
	ids.push(...await createTrips(31));
	const a = await page();
	expect(a.rows).toHaveLength(50);
	expect(a.next).toBe(ids.sort()[49]);
	const b = await page(owner, a.next);
	expect(b.next).toBeNull();
	expect([...a.rows, ...b.rows].map(row => row.id)).toEqual(ids);
});

it("same-names: gross shares survive receipt; only the payer sees private spending", async () => {
	const { owner, editor, viewer, trip, admin } = fixture.ready();
	const result = runLocalSql(`
		begin;
		set local request.jwt.claim.sub='${owner.id}';
		select public.create_expense_v2('${trip.id}',null,null,'식사',100,'KRW',100,1,
			'same_currency',null,null,null,null,'${owner.id}','2026-09-01',memo,'shared',
			array['${owner.id}','${editor.id}','${viewer.id}']::uuid[],array[60,35,5]::bigint[],'profile-'||n)
		from unnest(array['{}','{bad}','{"isDeposit":true}','{"payerType":"shared"}',
			'{"paymentType":"common"}','{"paymentType":"private"}']) with ordinality as data(memo,n);
		commit;`);
	expect(result.succeeded).toBeTrue();
	const ids = z.array(z.uuid()).length(6).parse(result.output.split("\n"));
	const before = await page(editor);
	const meal = (amount: string) => ({ title: "식사", amount_minor: amount, legacy_amount: null });
	expect(before.rows[0]?.spending).toEqual([meal("70")]);
	expect((await page(viewer)).rows[0]?.spending).toEqual([meal("10")]);
	for (const id of ids.slice(0, 2)) {
		const snapshot = await owner.client.rpc("trip_settlement_snapshot", { p_trip_id: trip.id });
		expect(snapshot.error).toBeNull();
		const { revision } = z.object({ revision: z.string() }).parse(snapshot.data);
		const confirmed = await owner.client.rpc("set_direct_receipt", {
			p_expense_id: id, p_user_id: editor.id, p_received: true,
			p_expected_revision: revision, p_request_id: crypto.randomUUID(),
		});
		expect(confirmed.error).toBeNull();
		expect(confirmed.data).toMatchObject({ changed: true, expense_id: id });
	}
	const receipt = await admin.from("expense_participants").select("id,settled_at")
		.in("expense_id", ids.slice(0, 2)).eq("user_id", editor.id).eq("is_settled", true);
	expect(receipt.error).toBeNull();
	expect(receipt.data).toHaveLength(2);
	z.array(z.object({ settled_at: z.iso.datetime({ offset: true }) })).length(2).parse(receipt.data);
	expect(await page(editor)).toEqual(before);
	const inserted = await editor.client.from("expenses").insert({
		trip_id: trip.id, title: "비공개", total_amount: 777, currency: "KRW", fx_rate: 1,
		paid_by: editor.id, expense_date: "2026-09-01", created_by: editor.id,
		usage_type: "individual", visibility: "private", memo: '{"paymentType":"private"}',
	});
	expect(inserted.error).toBeNull();
	expect((await page(editor)).rows[0]?.spending).toEqual(expect.arrayContaining([
		meal("70"), { title: "비공개", amount_minor: "777", legacy_amount: null },
	]));
	expect((await page(owner)).rows[0]?.spending).toEqual([meal("220")]);
	expect((await page(viewer)).rows[0]?.spending).toEqual([meal("10")]);
});

it("wrong-viewer: rejects forbidden roles, invalid limits and foreign or revoked cursors", async () => {
	const { owner, viewer, trip, outsider, outsiderTrip, anonymous, admin } = fixture.ready();
	for (const client of [anonymous, admin]) {
		const response = await client.rpc(rpc);
		expect(response.error?.code).toBe("42501");
		expect(response.data).toBeNull();
	}
	for (const limit of [0, -1, 51, null]) {
		expect((await owner.client.rpc(rpc, { p_limit: limit })).error?.message).toBe("invalid_limit");
	}
	expect((await page(outsider)).rows.map(row => row.id)).toEqual([outsiderTrip.id]);
	expect((await outsider.client.rpc(rpc, { p_after_trip_id: trip.id })).error?.message).toBe("invalid_cursor");
	const removed = await admin.from("trip_members").update({ status: "pending" })
		.eq("user_id", viewer.id).eq("trip_id", trip.id).select("user_id").single();
	expect(removed.error).toBeNull();
	expect((await page(viewer)).rows).toEqual([]);
	expect((await viewer.client.rpc(rpc, { p_after_trip_id: trip.id })).error?.message).toBe("invalid_cursor");
	expect((await page()).rows[0]?.companions.map(person => person.id)).not.toContain(viewer.id);
});

it("wrong-viewer: fixed-path owner has active RLS and no email or mutation privileges", () => {
	const privileges = runLocalSql(`
		select r.rolname='profile_reader_20261221' and not (r.rolcanlogin or r.rolinherit or r.rolbypassrls or r.rolsuper)
			and p.prosecdef and p.proconfig @> array['search_path=pg_catalog']
			and not exists(select from aclexplode(p.proacl) where grantee=0 and privilege_type='EXECUTE')
			and not has_column_privilege(r.oid,'public.profiles','email','select')
			and not has_any_column_privilege(r.oid,'public.expenses','update')
		from pg_proc p join pg_roles r on p.proowner=r.oid where p.oid='public.my_travel_stats_page(uuid,integer)'::regprocedure;
		begin;
		set local role profile_reader_20261221;
		select bool_and(row_security_active(tbl::regclass)) from unnest(array['public.trips','public.profiles',
			'public.trip_members','public.expenses','public.expense_participants','public.expense_participant_minor',
			'public.expense_currency_ledger','public.currency_catalog']) tbl;
		rollback;`);
	expect(privileges).toEqual({ succeeded: true, output: "t\nt" });
});
