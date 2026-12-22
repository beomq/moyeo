import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import {
	GlobalTripFixture,
	LocalSqlSession,
	type ReadyGlobalTripFixture,
	runLocalSql,
	waitForBlockedTransactions,
} from "./global_trip_test_support";

type TripSnapshot = {
	readonly title: string;
	readonly start_date: string;
	readonly end_date: string;
	readonly description: string | null;
	readonly base_currency: string;
};

async function snapshot(
	ready: ReadyGlobalTripFixture,
	tripId = ready.trip.id,
): Promise<TripSnapshot> {
	const row = await ready.admin
		.from("trips")
		.select("title,start_date,end_date,description,base_currency")
		.eq("id", tripId)
		.single();
	expect(row.error).toBeNull();
	return row.data as TripSnapshot;
}

function patch(
	client: SupabaseClient,
	tripId: string,
	body: Record<string, unknown>,
) {
	return client.rpc("patch_trip_metadata", {
		p_trip_id: tripId,
		p_patch: body,
	});
}

const legacyDescription = {
	country: "일본",
	city: "도쿄",
	coverImageUrl: "/api/places/photo?ref=existing",
	customNote: { keep: true },
};

describe("trip metadata patch", () => {
	let fixture: GlobalTripFixture;

	beforeEach(async () => {
		fixture = new GlobalTripFixture();
		await fixture.initialize();
		const ready = fixture.ready();
		const seeded = await ready.admin
			.from("trips")
			.update({ description: JSON.stringify(legacyDescription) })
			.eq("id", ready.trip.id);
		expect(seeded.error).toBeNull();
	}, 60_000);

	afterEach(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("overlap-preserved: treasurer and period/title edits both survive", async () => {
		const ready = fixture.ready();
		const before = await snapshot(ready);

		const assigned = await patch(ready.owner.client, ready.trip.id, {
			treasurer_id: ready.editor.id,
		});
		expect(assigned.error).toBeNull();

		const [renamed, reassigned] = await Promise.all([
			patch(ready.owner.client, ready.trip.id, {
				title: "  겹치는 도쿄 여행  ",
				start_date: "2026-12-18",
				end_date: "2026-12-24",
			}),
			patch(ready.owner.client, ready.trip.id, {
				treasurer_id: ready.viewer.id,
			}),
		]);
		expect(renamed.error).toBeNull();
		expect(reassigned.error).toBeNull();
		for (const result of [assigned, renamed, reassigned]) {
			expect(result.data).toMatchObject({ id: ready.trip.id, affected_rows: 1 });
		}

		const after = await snapshot(ready);
		expect(after.title).toBe("겹치는 도쿄 여행");
		expect(after.start_date).toBe("2026-12-18");
		expect(after.end_date).toBe("2026-12-24");
		expect(after.base_currency).toBe(before.base_currency);
		expect(JSON.parse(after.description ?? "null")).toEqual({
			...legacyDescription,
			treasurerId: ready.viewer.id,
		});

		const coverPath = `trips/${ready.trip.id}/cover_1.jpg`;
		const covered = await patch(ready.owner.client, ready.trip.id, {
			title: "겹치는 도쿄 여행",
			start_date: "2026-12-18",
			end_date: "2026-12-25",
			cover_image_path: coverPath,
		});
		expect(covered.error).toBeNull();
		expect(covered.data).toMatchObject({
			affected_rows: 1,
			id: ready.trip.id,
			end_date: "2026-12-25",
			base_currency: before.base_currency,
		});
		const retry = await patch(ready.owner.client, ready.trip.id, {
			cover_image_path: coverPath,
		});
		expect(retry.error).toBeNull();
		expect(retry.data).toMatchObject({ affected_rows: 1 });
		expect(JSON.parse((await snapshot(ready)).description ?? "null")).toEqual({
			...legacyDescription, coverImageUrl: coverPath, treasurerId: ready.viewer.id,
		});
		const removed = await patch(ready.owner.client, ready.trip.id, {
			cover_image_path: null,
		});
		expect(removed.error).toBeNull();
		expect(JSON.parse((await snapshot(ready)).description ?? "null")).toEqual(
			{
				...legacyDescription,
				coverImageUrl: null,
				treasurerId: ready.viewer.id,
			},
		);
	});

	it("overlap-preserved: an empty description gains only the patched key", async () => {
		const ready = fixture.ready();
		const cleared = await ready.admin
			.from("trips")
			.update({ description: "" })
			.eq("id", ready.trip.id);
		expect(cleared.error).toBeNull();

		const assigned = await patch(ready.owner.client, ready.trip.id, {
			treasurer_id: ready.owner.id,
		});
		expect(assigned.error).toBeNull();
		expect(JSON.parse((await snapshot(ready)).description ?? "null")).toEqual(
			{ treasurerId: ready.owner.id },
		);
	});

	it("stale-viewer: non-owners, departed targets and malformed patches change nothing", async () => {
		const ready = fixture.ready();
		const assigned = await patch(ready.owner.client, ready.trip.id, {
			treasurer_id: ready.editor.id,
		});
		expect(assigned.error).toBeNull();
		const before = await snapshot(ready);
		const unrelated = await snapshot(ready, ready.outsiderTrip.id);

		const denials = await Promise.all([
			patch(ready.editor.client, ready.trip.id, {
				treasurer_id: ready.editor.id,
			}),
			patch(ready.viewer.client, ready.trip.id, {
				treasurer_id: ready.viewer.id,
			}),
			patch(ready.editor.client, ready.trip.id, {
				title: "편집자 제목",
				start_date: "2026-12-01",
				end_date: "2026-12-02",
			}),
			patch(ready.outsider.client, ready.trip.id, {
				treasurer_id: ready.outsider.id,
			}),
			patch(ready.owner.client, ready.outsiderTrip.id, {
				treasurer_id: ready.owner.id,
			}),
		]);
		for (const denial of denials) {
			expect(denial.error?.code).toBe("42501");
			expect(denial.error?.message).toContain("trip_metadata_forbidden");
		}
		const anonymous = await patch(ready.anonymous, ready.trip.id, {
			treasurer_id: ready.owner.id,
		});
		expect(anonymous.error).not.toBeNull();

		const outsiderTarget = await patch(ready.owner.client, ready.trip.id, {
			treasurer_id: ready.outsider.id,
		});
		expect(outsiderTarget.error?.message).toContain(
			"trip_treasurer_not_accepted",
		);

		const makePending = await ready.admin
			.from("trip_members")
			.update({ status: "pending" })
			.eq("trip_id", ready.trip.id)
			.eq("user_id", ready.viewer.id);
		expect(makePending.error).toBeNull();
		const pendingTarget = await patch(ready.owner.client, ready.trip.id, {
			treasurer_id: ready.viewer.id,
		});
		expect(pendingTarget.error?.message).toContain(
			"trip_treasurer_not_accepted",
		);

		const departed = await ready.admin
			.from("trip_members")
			.delete()
			.eq("trip_id", ready.trip.id)
			.eq("user_id", ready.viewer.id);
		expect(departed.error).toBeNull();
		const departedTarget = await patch(ready.owner.client, ready.trip.id, {
			treasurer_id: ready.viewer.id,
		});
		expect(departedTarget.error?.message).toContain(
			"trip_treasurer_not_accepted",
		);

		const malformed: ReadonlyArray<readonly [Record<string, unknown>, string]> =
			[
				[{}, "trip_metadata_invalid"],
				[{ base_currency: "USD" }, "trip_metadata_unknown_key"],
				[{ title: "x", country: "가상국" }, "trip_metadata_unknown_key"],
				[{ title: "   " }, "trip_metadata_invalid"],
				[{ start_date: "2026-12-20" }, "trip_metadata_invalid"],
				[
					{ start_date: "2026-12-20", end_date: "2026-12-19" },
					"trip_metadata_invalid_range",
				],
				[
					{ start_date: "2026-02-30", end_date: "2026-03-01" },
					"trip_metadata_invalid",
				],
				[{ treasurer_id: "not-a-uuid" }, "trip_metadata_invalid"],
				[
					{ cover_image_path: `trips/${ready.outsiderTrip.id}/cover.jpg` },
					"trip_metadata_invalid_cover",
				],
				[
					{ cover_image_path: `trips/${ready.trip.id}/../x.jpg` },
					"trip_metadata_invalid_cover",
				],
			];
		for (const [body, code] of malformed) {
			const rejected = await patch(ready.owner.client, ready.trip.id, body);
			expect(rejected.error?.message).toContain(code);
		}

		expect(await snapshot(ready)).toEqual(before);
		expect(await snapshot(ready, ready.outsiderTrip.id)).toEqual(unrelated);
	});

	it("rejects blank controls and non-app covers atomically", async () => {
		const ready = fixture.ready();
		const before = await snapshot(ready);
		const folder = `trips/${ready.trip.id}`;
		const paths = [
			`${folder}/.`, `${folder}/..`, `${folder}/other.txt`,
			`${folder}/cover_1Xjpg`, `${folder}/cover_a.jpg`,
			`${folder}\\cover_1.jpg`, `${folder}//cover_1.jpg`,
			`trips/${ready.outsiderTrip.id}/cover_1.jpg`,
		];
		const invalid = await Promise.all([
			patch(ready.owner.client, ready.trip.id, { title: "\t\n" }),
			...paths.map((cover_image_path) => patch(ready.owner.client, ready.trip.id, {
				title: "must roll back", cover_image_path,
			})),
		]);
		expect(invalid.map((result) => result.error?.message)).toEqual([
			"trip_metadata_invalid", ...paths.map(() => "trip_metadata_invalid_cover"),
		]);
		expect(await snapshot(ready)).toEqual(before);
	});

	it("stale-viewer: waits for target membership and rejects concurrent departure", async () => {
		const ready = fixture.ready();
		const before = await snapshot(ready);
		const session = await LocalSqlSession.open();
		try {
			await session.send(`begin;
				delete from public.trip_members where trip_id='${ready.trip.id}'
					and user_id='${ready.viewer.id}' returning 'held:' || pg_backend_pid();`);
			const { match } = await session.waitFor(/held:(\d+)/);
			const pending = Promise.resolve(patch(ready.owner.client, ready.trip.id, {
				treasurer_id: ready.viewer.id,
			}));
			const blocked = await waitForBlockedTransactions(Number(match[1]), 1);
			await session.close(true);
			const result = await pending;
			expect(blocked).toHaveLength(1);
			expect(result.error?.message).toBe("trip_treasurer_not_accepted");
			expect(await snapshot(ready)).toEqual(before);
		} finally {
			await session.close();
		}
	});

	it("refuses misleading success when a trigger suppresses the update", () => {
		const ready = fixture.ready();
		const result = runLocalSql(`begin;
			create function pg_temp.skip_patch() returns trigger language plpgsql
				as $$ begin return null; end $$;
			create trigger skip_patch before update on public.trips
				for each row execute function pg_temp.skip_patch();
			set local role authenticated;
			set local request.jwt.claim.sub = '${ready.owner.id}';
			do $$ begin
				perform public.patch_trip_metadata('${ready.trip.id}', '{"title":"skipped"}');
				raise exception 'unexpected_success';
			exception when insufficient_privilege then
				if sqlerrm <> 'trip_metadata_forbidden' then raise; end if;
			end $$;
			select 'rejected';
			rollback;`);
		expect(result).toEqual({ succeeded: true, output: "rejected" });
	});

	it("stale-viewer: the same session loses editing rights on ownership transfer", async () => {
		const ready = fixture.ready();
		const before = await snapshot(ready);
		const transfer = await ready.owner.client.rpc("transfer_trip_ownership", {
			p_trip_id: ready.trip.id,
			p_new_owner_id: ready.editor.id,
		});
		expect(transfer.error).toBeNull();
		const stale = await patch(ready.owner.client, ready.trip.id, { title: "stale" });
		expect(stale.error?.message).toBe("trip_metadata_forbidden");
		expect(await snapshot(ready)).toEqual(before);
		const current = await patch(ready.editor.client, ready.trip.id, { title: "current" });
		expect(current.error).toBeNull();
		expect(current.data).toMatchObject({ affected_rows: 1, title: "current" });
	});

	it("stale-viewer: free-text descriptions are never rewritten", async () => {
		const ready = fixture.ready();
		const freeText = "부모님과 가는 첫 해외여행";
		const seeded = await ready.admin
			.from("trips")
			.update({ description: freeText })
			.eq("id", ready.trip.id);
		expect(seeded.error).toBeNull();

		const rejected = await patch(ready.owner.client, ready.trip.id, {
			treasurer_id: ready.editor.id,
		});
		expect(rejected.error?.message).toContain(
			"trip_description_not_mergeable",
		);
		expect((await snapshot(ready)).description).toBe(freeText);

		const renamed = await patch(ready.owner.client, ready.trip.id, {
			title: "제목만 변경",
		});
		expect(renamed.error).toBeNull();
		const after = await snapshot(ready);
		expect(after.title).toBe("제목만 변경");
		expect(after.description).toBe(freeText);
	});

	it("grants execution to authenticated callers only", async () => {
		const ready = fixture.ready();
		const serviceCall = await patch(ready.admin, ready.trip.id, {
			title: "서비스 역할",
		});
		expect(serviceCall.error).not.toBeNull();
		expect((await snapshot(ready)).title).toBe(ready.trip.title);
	});

	it("enforces RLS and column privileges under the actual RPC owner", () => {
		const ready = fixture.ready();
		const result = runLocalSql(`begin;
			select r.rolname as rpc_owner, p.oid as rpc_oid
			from pg_proc p join pg_roles r on r.oid=p.proowner
			where p.oid='public.patch_trip_metadata(uuid,jsonb)'::regprocedure
			\\gset
			select rolcanlogin, rolinherit, rolbypassrls, rolsuper, rolcreaterole,
				proconfig = array['search_path=pg_catalog'],
				has_function_privilege('authenticated',p.oid,'execute'),
				has_function_privilege('anon',p.oid,'execute'),
				has_function_privilege('service_role',p.oid,'execute'),
				exists(select from aclexplode(proacl) where grantee=0 and privilege_type='EXECUTE')
			from pg_proc p join pg_roles r on r.oid=p.proowner where p.oid=:rpc_oid;
			set local role :"rpc_owner";
			set local request.jwt.claim.sub = '${ready.owner.id}';
			select row_security_active('public.trips'), row_security_active('public.trip_members'),
				has_schema_privilege('public','create'),
				has_table_privilege('public.trips','INSERT,DELETE,TRUNCATE'),
				has_table_privilege('public.trip_members','INSERT,DELETE,TRUNCATE');
			select attrelid::regclass,
				string_agg(attname,',' order by attname) filter (where has_column_privilege(attrelid,attnum,'SELECT')),
				string_agg(attname,',' order by attname) filter (where has_column_privilege(attrelid,attnum,'UPDATE'))
			from pg_attribute where attnum>0 and not attisdropped
				and attrelid in ('public.trips'::regclass,'public.trip_members'::regclass)
			group by attrelid order by attrelid::regclass::text;
			select count(*) from public.trips where id in ('${ready.trip.id}','${ready.outsiderTrip.id}');
			select count(*) from public.trip_members where trip_id='${ready.trip.id}';
			do $$ begin
				update public.trip_members set id=gen_random_uuid() where trip_id='${ready.trip.id}';
				raise exception 'unexpected_member_write';
			exception when insufficient_privilege then
				if position('row-level security' in sqlerrm)=0 then raise; end if;
			end $$;
			set local request.jwt.claim.sub = '${ready.viewer.id}';
			select count(*) from public.trips where id='${ready.trip.id}';
			select count(*) from public.trip_members where trip_id='${ready.trip.id}';
			rollback;`);
		expect(result.succeeded).toBe(true);
		expect(result.output.split("\n")).toEqual([
			"f|f|f|f|f|t|t|f|f|f",
			"t|t|f|f|f",
			"trip_members|role,status,trip_id,user_id|id",
			"trips|base_currency,description,end_date,id,start_date,title,updated_at|description,end_date,start_date,title,updated_at",
			"1", "3", "0", "0",
		]);
	});
});
