import { describe, expect, it } from "bun:test";
import { z } from "zod";
import type { GlobalTripActor, GlobalTripFixture } from "./global_trip_test_support";
import { cancelArgs, confirmArgs, expense, openBatch, readBook, result, sql, success } from "./settlement_batch_support";

type RequestFactory = (actor: GlobalTripActor, body: Record<string, string>) => Promise<() => Promise<Response>>;
const lease = z.tuple([z.object({ job_id: z.uuid(), attempt: z.int().positive(), claimed: z.literal(true) })]);

export function lifecycleGuards(request: RequestFactory, current: () => GlobalTripFixture) {
	describe("deletion guards", () => {
		it("orphaned-running: the expired worker cannot renew, delete or fail the second attempt", async () => {
			const { owner, admin, trip, editor, anonymous, outsider, viewer } = current().ready();
			const args = { p_trip_id: trip.id, p_idempotency_key: crypto.randomUUID() };
			for (const client of [anonymous, editor.client, viewer.client, outsider.client, admin]) {
				expect((await client.rpc("claim_trip_deletion", args)).error).not.toBeNull();
			}
			expect(sql(`select count(*) from private.trip_deletion_jobs where trip_id='${trip.id}'`)).toBe("0");
			const claim = async () => lease.parse(await success(owner, "claim_trip_deletion", args))[0];
			const first = await claim();
			const step = { p_job_id: first.job_id, p_attempt: first.attempt, p_trip_id: trip.id, p_action: "renew" };
			for (const client of [owner.client, anonymous, outsider.client, editor.client, viewer.client]) {
				expect((await client.rpc("trip_deletion_step", step)).error?.code).toBe("42501");
				expect((await client.rpc("reconcile_account_erasure_expenses", { p_subject_id: editor.id })).error?.code).toBe("42501");
				expect((await client.rpc("account_erasure_step", { p_job_id: first.job_id, p_subject_id: editor.id,
					p_attempt: 0, p_action: "claim" })).error?.code).toBe("42501");
			}
			const change = async (p_action: string, p_attempt = first.attempt) => {
				const call = await admin.rpc("trip_deletion_step", { ...step, p_action, p_attempt });
				expect(call.error).toBeNull();
				return call.data;
			};
			const job = `from private.trip_deletion_jobs where id='${first.job_id}'`;
			expect(sql(`select lease_until>updated_at+interval '120 seconds' ${job}`)).toBe("t");
			sql(`update private.trip_deletion_jobs set lease_until=now()+interval '20 seconds' where id='${first.job_id}'`);
			expect(await change("renew")).toBeTrue();
			expect(sql(`select lease_until>now()+interval '120 seconds' ${job}`)).toBe("t");
			sql(`update private.trip_deletion_jobs set lease_until=now()-interval '1 second' where id='${first.job_id}'`);
			const second = await claim();
			expect(second).toEqual({ job_id: first.job_id, attempt: 2, claimed: true });
			for (const action of ["renew", "delete", "completed", "failed"]) expect(await change(action)).toBeFalse();
			expect(await change("completed", 2)).toBeFalse();
			expect(await change("invalid", 2)).toBeFalse();
			expect((await admin.rpc("write_trip_deletion_status", { p_job_id: first.job_id, p_status: "failed" })).data).toBeFalse();
			expect(sql(`select status,attempt ${job}`)).toBe("running|2");
			expect(await change("delete", 2)).toBeTrue();
			expect(await change("failed", 2)).toBeFalse();
			const recover = await request(owner, { action: "delete_trip", tripId: trip.id, idempotencyKey: args.p_idempotency_key });
			expect((await recover()).status).toBe(200);
			expect(sql(`select status,attempt ${job}`)).toBe("completed|2");
		});

		it("orphaned-running: ownership transfer denies the former owner before storage work", async () => {
			const fixture = current();
			const { owner, trip, editor, admin } = fixture.ready();
			const idempotencyKey = crypto.randomUUID();
			const path = `trips/${trip.id}/photos/${crypto.randomUUID()}/photo.jpg`;
			await fixture.trackObject(path);
			expect((await admin.storage.from("trip-assets").upload(path, new Uint8Array([1]))).error).toBeNull();
			const erase = await request(owner, { action: "delete_trip", tripId: trip.id, idempotencyKey });
			const [job] = lease.parse(await success(owner, "claim_trip_deletion", {
				p_trip_id: trip.id, p_idempotency_key: idempotencyKey,
			}));
			expect(await success(owner, "transfer_trip_ownership", { p_trip_id: trip.id, p_new_owner_id: editor.id })).toBe(editor.id);
			expect((await admin.rpc("trip_deletion_step", { p_job_id: job.job_id, p_trip_id: trip.id,
				p_attempt: 1, p_action: "renew" })).data).toBeFalse();
			sql(`update private.trip_deletion_jobs set lease_until=now()-interval '1 second' where id='${job.job_id}'`);
			expect((await erase()).status).toBe(404);
			expect(sql(`select (select count(*) from storage.objects where name='${path}'),
				(select count(*) from trip_members where trip_id='${trip.id}' and role='owner' and user_id='${editor.id}'),
				(select attempt from private.trip_deletion_jobs where id='${job.job_id}')`)).toBe("1|1|1");
		});

		it("erase-and-preserve: completed receipt loses personal attribution but not its time or amount", async () => {
			const f = current().ready();
			const { owner, editor, viewer } = f;
			await expense(f, { payer: editor, shares: [[viewer, 40]] });
			const b = await openBatch(f);
			const closed = result.parse(await success(editor, "confirm_settlement_transfer", confirmArgs(b, b.transfers[0].transfer_id)));
			const received = (await readBook(f)).batch_history[0].transfers[0].received_at;
			expect(received).not.toBeNull();
			const erase = await request(editor, { action: "erase_account" });
			expect((await erase()).status).toBe(200);
			// The ordinary live-route fixture requires both UUIDs. Erased history
			// instead requires a null recipient and the original receipt timestamp.
			const history = z.object({ batch_history: z.tuple([z.object({
				batch_id: z.literal(b.batch_id), batch_version: z.string().regex(/^[1-9]\d*$/),
				status: z.literal("closed"), can_cancel: z.literal(false), review_reason: z.literal("account_erased"),
				transfers: z.tuple([z.object({ transfer_id: z.literal(b.transfers[0].transfer_id),
					from_user_id: z.literal(viewer.id), to_user_id: z.null(), received_by: z.null(),
					received_at: z.iso.datetime({ offset: true }), amount_minor: z.literal("40") })]),
			})]) }).parse(await success(owner, "trip_settlement_snapshot", { p_trip_id: f.trip.id })).batch_history[0];
			expect(history).toMatchObject({ status: "closed", can_cancel: false, review_reason: "account_erased",
				transfers: [{ amount_minor: "40", received_by: null, to_user_id: null, received_at: received }] });
			expect(history.batch_version).not.toBe(closed.batch_version);
			expect((await owner.client.rpc("request_batch_cancel", cancelArgs(history))).error?.message).toBe("batch_review");
			expect(sql(`select count(*),count(actor_id) from private.settlement_events where batch_id='${b.batch_id}'`)).toBe("2|1");
			const next = await expense(f, { payer: viewer, shares: [[owner, 30]] });
			expect(await success(owner, "preview_trip_settlement", { p_trip_id: f.trip.id })).toMatchObject({
				expense_ids: [next], outstanding_minor: "30", transfers: [
					{ from_user_id: owner.id, to_user_id: viewer.id, amount_minor: "30" },
				],
			});
		});

		it("erase-and-preserve: private shopping links and both command results disappear without moving another balance", async () => {
			const f = current().ready();
			const { trip, owner, editor, viewer } = f;
			await success(owner, "patch_trip_metadata", { p_trip_id: trip.id, p_patch: { treasurer_id: editor.id } });
			await expense(f, { payer: viewer, shares: [[owner, 90]] });
			const before = await readBook(f);
			const item = await owner.client.from("shopping_items").insert({ created_by: owner.id,
				trip_id: trip.id, name: "초콜릿", currency: "KRW", target_price: "10" }).select("id,updated_at").single();
			expect(item.error).toBeNull();
			const { id, updated_at } = z.object({ id: z.uuid(), updated_at: z.string() }).parse(item.data);
			const args = { item_id: id, expected_updated_at: updated_at, actual_minor: "125", currency: "KRW",
				add_private: true, fx_to_base: "1", request_id: crypto.randomUUID() };
			const purchase = z.object({ expense_id: z.uuid(), created: z.literal(true), buyer: z.literal(editor.id) })
				.parse(await success(editor, "complete_shopping_purchase", args));
			expect(await success(editor, "complete_shopping_purchase", args)).toMatchObject(purchase);
			const census = () => sql(`select
				(select count(*) from private.shopping_costs where item_id='${id}'),
				(select count(*) from expenses where id='${purchase.expense_id}' and visibility='private'),
				(select count(*) from private.settlement_commands where actor_id='${editor.id}'
					or result::text like '%${purchase.expense_id}%' or result::text like '%${editor.id}%')`);
			expect(census()).toBe("1|1|2");
			const erase = await request(editor, { action: "erase_account" });
			expect((await erase()).status).toBe(200);
			expect(census()).toBe("0|0|0");
			expect(await readBook(f)).toMatchObject({ balances: before.balances, pending: before.pending, confirmed_total_minor: "90" });
			expect(sql(`select is_purchased,actual_price::integer from shopping_items where id='${id}'`)).toBe("t|125");
			expect(sql(`select coalesce(description,'') not like '%${editor.id}%' from trips where id='${trip.id}'`)).toBe("t");
		});

		it("erase-and-preserve: partial receipt stays on its original route, never a direct or pending receipt", async () => {
			const f = current().ready();
			const { owner, editor, viewer } = f;
			const id = await expense(f, { payer: viewer, shares: [[owner, 80], [editor, 20]] });
			expect(sql(`begin; set local role expense_eraser_20261221;
				select count(id) from expenses where id='${id}';
				select count(user_id) from expense_participants where user_id='${editor.id}';
				rollback`)).toBe("0\n0");
			const b = await openBatch(f);
			const paid = b.transfers.find(t => t.from_user_id === owner.id);
			if (!paid) throw new TypeError("missing_route");
			const partial = result.parse(await success(viewer, "confirm_settlement_transfer", confirmArgs(b, paid.transfer_id)));
			expect(partial.status).toBe("partial");
			const erase = await request(editor, { action: "erase_account" });
			expect((await erase()).status).toBe(200);
			const snapshot = await success(viewer, "trip_settlement_snapshot", { p_trip_id: f.trip.id });
			expect(sql("select count(*) from private.expense_erasure_scope")).toBe("0");
			expect(snapshot).toMatchObject({ complete: false, confirmed_total_minor: "100", pending: { share_count: 0 },
				active_batch: { status: "review", remaining_transfers: [], can_cancel: false,
					transfers: expect.arrayContaining([
						expect.objectContaining({ transfer_id: paid.transfer_id, amount_minor: "80", received_by: viewer.id }),
						expect.objectContaining({ from_user_id: null, amount_minor: "20", received_at: null, can_confirm: false }),
					]) } });
			expect(sql(`select user_id,is_settled,settled_at is null from expense_participants where expense_id='${id}'`))
				.toBe(`${owner.id}|f|t`);
		});

		it("erase-and-preserve: deleting a direct debtor redacts only that receipt key, not the other debtor's timestamp", async () => {
			const f = current().ready();
			const { owner, editor, viewer } = f;
			const id = await expense(f, { payer: owner, shares: [[viewer, 80], [editor, 20]] });
			for (const debtor of [viewer, editor]) {
				await success(owner, "set_direct_receipt", { p_expense_id: id, p_user_id: debtor.id,
					p_received: true, p_expected_revision: (await readBook(f)).revision, p_request_id: crypto.randomUUID() });
			}
			const timestamp = () => sql(`select settled_at from expense_participants where user_id='${viewer.id}' and expense_id='${id}'`);
			const before = timestamp();
			expect(before).not.toBe("");
			const erase = await request(editor, { action: "erase_account" });
			expect((await erase()).status).toBe(200);
			expect(timestamp()).toBe(before);
			expect(sql(`select memo::jsonb->'settledSplits'=jsonb_build_object('${viewer.id}',true)
				from expenses where id='${id}'`)).toBe("t");
			expect(sql(`select count(*),count(user_id) from private.direct_receipt_events where expense_id='${id}'`)).toBe("2|1");
		});
	});
}

export function lifecycleRoles() {
	it("exposes only the role-specific entry points and keeps RLS active for both restricted owners", () => {
		expect(sql(`select count(*) from pg_proc p join pg_roles r on p.proowner=r.oid
			where p.pronamespace='public'::regnamespace and p.proname in ('claim_trip_deletion','reconcile_account_erasure_expenses')
			and p.prosecdef and p.proconfig=array['search_path=pg_catalog, public']
			and not (r.rolsuper or r.rolinherit or r.rolcanlogin or r.rolbypassrls)
			and not exists(select from aclexplode(p.proacl) where grantee=0 and privilege_type='EXECUTE')
			and has_function_privilege('authenticated',p.oid,'execute')=(p.proname='claim_trip_deletion')
			and has_function_privilege('service_role',p.oid,'execute')=(p.proname='reconcile_account_erasure_expenses')
			and not has_function_privilege('anon',p.oid,'execute');
			set role trip_claim_20261221;
			select row_security_active('trips'),row_security_active('trip_members'),row_security_active('private.trip_deletion_jobs');
			reset role; set role expense_eraser_20261221;
			select row_security_active('expenses'),row_security_active('expense_participants');
			reset role;
			select count(*) from supabase_migrations.schema_migrations where version in ('202612210007','202612210008')`))
			.toBe("2\nt|t|t\nt|t\n2");
	});
}
