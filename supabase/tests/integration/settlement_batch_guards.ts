import { expect, it } from "bun:test";
import { z } from "zod";
import type { ReadyGlobalTripFixture } from "./global_trip_test_support";
import { cancelArgs, confirmArgs, expense, openArgs, openBatch, readBook, readPreview, result, sql, success } from "./settlement_batch_support";

export function batchGuards(ready: () => ReadyGlobalTripFixture) {
	it("RPC owners keep RLS, cannot write direct receipts, and expose no internal storage or entry points", () => {
		const protectedTables = ["public.trips", "public.trip_members", "public.expenses", "public.expense_participants",
			"public.expense_currency_ledger", "public.expense_participant_minor", "public.expense_currency_drafts",
			"public.currency_catalog", "private.settlement_batches", "private.settlement_batch_shares",
			"private.settlement_transfers", "private.settlement_events"];
		expect(sql(`select count(*) from pg_proc p join pg_roles r on r.oid=p.proowner
			where p.pronamespace='public'::regnamespace and p.proname in ('preview_trip_settlement','open_settlement_batch',
				'confirm_settlement_transfer','ack_batch_reversal','request_batch_cancel','trip_settlement_snapshot',
				'trip_expense_detail','trip_expense_page')
			and p.prosecdef and p.proconfig @> array['search_path=pg_catalog']
			and not (r.rolsuper or r.rolinherit or r.rolcanlogin or r.rolbypassrls)
			and not exists(select from aclexplode(p.proacl) where grantee=0 and privilege_type='EXECUTE')
			and has_function_privilege('authenticated',p.oid,'execute')
			and not has_function_privilege('service_role',p.oid,'execute') and not has_function_privilege('anon',p.oid,'execute')
			and not has_any_column_privilege(r.oid,'public.expense_participants','update,insert')
			and not has_table_privilege(r.oid,'public.expense_participants','delete')
			and not has_column_privilege(r.oid,'public.expenses','paid_by','update');
			select count(*) from pg_proc p cross join unnest(array['authenticated','anon','service_role']) as a(role)
			where p.pronamespace='private'::regnamespace and (p.proname like '%batch%' or p.proname='trip_settlement_snapshot')
				and has_function_privilege(a.role,p.oid,'execute');
			select count(*) from pg_class c cross join unnest(array['authenticated','anon','service_role']) as a(role)
			where c.relnamespace='private'::regnamespace and c.relname in
				('settlement_batches','settlement_transfers','settlement_batch_shares','settlement_events')
				and has_table_privilege(a.role,c.oid,'select,insert,update,delete');
			${["batch_writer_20261221", "batch_guard_20261221", "settlement_reader_20261221"].map((role) => `
				set role ${role};
				select bool_and(row_security_active(tbl::regclass)) from unnest(array['${protectedTables.join("','")}']) tbl;
				reset role;`).join("")}`)).toBe("8\n0\n0\nt\nt\nt");
	});

	it("rejects forged intent, missing arguments, outsiders, role loss and other people's receipt/return", async () => {
		const f = ready();
		const { trip, owner, editor, viewer, outsider, anonymous, admin } = f;
		await expense(f, { payer: viewer, shares: [[owner, 100]] });
		const before = await readPreview(f);
		const args = openArgs(f, before.revision);
		for (const actor of [editor, viewer, outsider]) {
			expect((await actor.client.rpc("open_settlement_batch", args)).error?.message).toBe("trip_owner_required");
		}
		for (const patch of [{ p_request_id: null }, { p_expected_revision: null }, { p_confirm_zero_net: null },
			{ p_confirm_zero_net: true }, { p_expected_revision: -1 }]) {
			expect((await owner.client.rpc("open_settlement_batch", { ...args, ...patch })).error?.message).toBe("invalid_command");
		}
		expect((await owner.client.rpc("open_settlement_batch", { ...args, p_request_id: "broken" })).error?.code).toBe("22P02");
		expect((await owner.client.rpc("open_settlement_batch", { ...args, p_amount_minor: "1" })).error?.code).toBe("PGRST202");
		expect((await outsider.client.rpc("preview_trip_settlement", { p_trip_id: trip.id })).error?.message).toBe("trip_not_found");
		const opened = await openBatch(f);
		const pay = confirmArgs(opened, opened.transfers[0].transfer_id);
		const cancel = cancelArgs(opened);
		for (const client of [admin, anonymous]) {
			for (const denied of await Promise.all([
				client.rpc("preview_trip_settlement", { p_trip_id: trip.id }), client.rpc("open_settlement_batch", args),
				client.rpc("confirm_settlement_transfer", pay), client.rpc("request_batch_cancel", cancel),
				client.rpc("ack_batch_reversal", { ...pay, p_reason: "returned" }),
			])) {
				expect(denied.error?.code).toBe("42501");
				expect(denied.data).toBeNull();
			}
		}
		for (const actor of [owner, editor, outsider]) {
			expect((await actor.client.rpc("confirm_settlement_transfer", pay)).error?.message).toBe("transfer_denied");
		}
		for (const patch of [{ p_transfer_id: null }, { p_request_id: null }, { p_expected_batch_version: null }]) {
			expect((await viewer.client.rpc("confirm_settlement_transfer", { ...pay, ...patch })).error?.message).toBe("invalid_command");
		}
		expect((await viewer.client.rpc("request_batch_cancel", cancel)).error?.message).toBe("trip_owner_required");
		const paid = result.parse(await success(viewer, "confirm_settlement_transfer", pay));
		expect((await owner.client.rpc("request_batch_cancel", cancel)).error?.message).toBe("stale");
		expect((await viewer.client.rpc("confirm_settlement_transfer", { ...pay, p_expected_batch_version: "2" })).error?.message)
			.toBe("idempotency_conflict");
		expect((await viewer.client.from("trip_members").delete().eq("trip_id", trip.id).eq("user_id", viewer.id)
			.select("id")).data).toHaveLength(1);
		expect((await viewer.client.rpc("confirm_settlement_transfer", pay)).error?.message).toBe("transfer_denied");
		expect((await owner.client.rpc("request_batch_cancel", cancelArgs(paid))).error?.message).toBe("batch_review");
		expect(sql(`select count(*) from private.settlement_events where batch_id='${opened.batch_id}'`)).toBe("2");
	});

	it("protects open and closed originals from legacy PATCH/DELETE, direct receipt, v2 replacement and base apply", async () => {
		const f = ready();
		const { owner, viewer, trip, admin } = f;
		const id = await expense(f, { payer: viewer, shares: [[owner, 100]] });
		const opened = await openBatch(f);
		const participant = z.uuid().parse(sql(`select id from public.expense_participants where expense_id='${id}'`));
		for (const stage of ["open", "closed"]) {
			if (stage === "closed") {
				await success(viewer, "confirm_settlement_transfer", confirmArgs(opened, opened.transfers[0].transfer_id));
			}
			const book = await readBook(f);
			const detail = () => success(viewer, "trip_expense_detail", { p_trip_id: trip.id, p_expense_id: id });
			const original = await detail();
			const page = z.object({ rows: z.array(z.unknown()) }).parse(await success(viewer, "trip_expense_page", {
				p_trip_id: trip.id, p_revision: book.revision, p_viewer_revision: book.viewer_revision,
			}));
			expect(page.rows).toEqual([original]);
			expect(original).toMatchObject({ settlement_kind: "batch", batch: { status: stage }, can_confirm_direct_receipt: false });
			const reviews = await success(owner, "preview_trip_base_currency_change", {
				p_trip_id: trip.id, p_new_base_currency: "USD", p_rates: { KRW: { fx_to_new_base: "0.001",
					fx_kind: "manual_actual", provider: null, quoted_at: null, rate_date: null, fetched_at: null } },
			});
			const legacy = await owner.client.from("expenses").update({
				settlement_status: stage === "closed" ? "unsplit" : "settled",
			}).eq("id", id);
			expect(legacy.error?.message).toBe("receipt_rpc_required");
			const v2 = await owner.client.rpc("update_expense_v2_amounts", {
				p_expense_id: id, p_original_amount_minor: 100, p_original_currency: "KRW", p_base_amount_minor: 100,
				p_fx_to_base: 1, p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null, p_rate_date: null,
				p_fetched_at: null, p_participant_ids: [viewer.id], p_participant_amounts_minor: [100],
			});
			expect(v2.error?.message).toBe("expense_locked");
			const forged = await admin.from("expense_currency_ledger").update({ confirmed_by: owner.id })
				.eq("expense_id", id).select("expense_id");
			expect(forged.error?.message).toBe("expense_locked");
			expect(forged.data).toBeNull();
			for (const denied of [
				await owner.client.from("expenses").delete().eq("id", id),
				await owner.client.from("expenses").update({ memo: "{} ", title: "changed" }).eq("id", id),
				await owner.client.from("expenses").update({ updated_at: "2026-01-01T00:00:00Z" }).eq("id", id),
				await admin.from("expense_currency_ledger").update({ base_amount_minor: 1 }).eq("expense_id", id),
				await admin.from("expense_participant_minor").delete().eq("expense_participant_id", participant),
				await viewer.client.rpc("set_direct_receipt", { p_expense_id: id, p_user_id: owner.id, p_received: true,
					p_expected_revision: book.revision, p_request_id: crypto.randomUUID() }),
				await owner.client.rpc("save_expense_change", { p_trip_id: trip.id, p_expense_id: id, p_command: "delete",
					p_expected_revision: book.revision, p_request_id: crypto.randomUUID() }),
				await owner.client.rpc("apply_trip_base_currency_change", { p_review_id: reviews }),
			]) expect(denied.error?.message).toBe("expense_locked");
			expect((await owner.client.from("expense_participants").update({ is_settled: true }).eq("id", participant))
				.error?.message).toBe("expense_locked");
			expect((await owner.client.rpc("set_expense_visibility", { p_expense_id: id, p_visibility: "private" })).error).not.toBeNull();
			expect(await detail()).toEqual(original);
			expect(await readBook(f)).toEqual(book);
		}
	});

	it("allows profile FK anonymisation of an FX confirmer but not a direct attribution rewrite", async () => {
		const f = ready();
		const { owner, editor, viewer, admin } = f;
		const id = await expense(f, { payer: viewer, shares: [[owner, 100]] });
		expect(await success(editor, "update_expense_v2_amounts", {
			p_expense_id: id, p_original_amount_minor: 100, p_original_currency: "USD", p_base_amount_minor: 100,
			p_fx_to_base: 100, p_fx_kind: "manual_actual", p_provider: null, p_quoted_at: null, p_rate_date: null,
			p_fetched_at: null, p_participant_ids: [owner.id], p_participant_amounts_minor: [100],
		})).toBe(id);
		const opened = await openBatch(f);
		const unchanged = `select confirmed_by='${editor.id}' from public.expense_currency_ledger where expense_id='${id}'`;
		expect(sql(unchanged)).toBe("t");
		const forged = await admin.from("expense_currency_ledger").update({ confirmed_by: null }).eq("expense_id", id);
		expect(forged.error?.message).toBe("expense_locked");
		expect(sql(`begin;
			delete from public.profiles where id='${editor.id}' returning 1;
			select confirmed_by is null,base_amount_minor from public.expense_currency_ledger where expense_id='${id}';
			select amount_minor from private.settlement_transfers where batch_id='${opened.batch_id}';
			rollback;`)).toBe("1\nt|100\n100");
		expect(sql(unchanged)).toBe("t");
	});

	it("isolates private writes, stale public previews and excluded common, deposit, individual, self and zero rows", async () => {
		const f = ready();
		const { owner, viewer, editor, trip } = f;
		const id = await expense(f, { payer: viewer, shares: [[editor, 0], [owner, "9007199254740993"]] });
		const stale = openArgs(f, (await readPreview(f)).revision);
		for (const memo of ['{"isDeposit":true}', '{"payerType":"shared"}', '{"paymentType":"private"}']) {
			await expense(f, { payer: owner, shares: [[viewer, 15]], memo });
		}
		await expense(f, { payer: editor, shares: [[owner, 3]], usage: "individual" });
		await expense(f, { payer: owner, shares: [[owner, 4]] });
		await expense(f, { payer: owner, shares: [[editor, 0]] });
		expect((await owner.client.rpc("open_settlement_batch", stale)).error?.message).toBe("stale");
		const before = await readPreview(f);
		const book = await readBook(f, editor);
		await success(editor, "save_private_expense", {
			p_trip_id: trip.id, p_title: "private", p_original_amount_minor: "72", p_original_currency: "KRW",
			p_fx_to_base: "1", p_expense_date: "2026-09-02", p_expected_revision: book.revision,
			p_expected_viewer_revision: book.viewer_revision, p_request_id: crypto.randomUUID(),
		});
		expect(await readPreview(f)).toEqual(before);
		expect((await readBook(f, editor)).viewer_revision).not.toBe(book.viewer_revision);
		expect(before).toMatchObject({ share_count: 1, expense_ids: [id], outstanding_minor: "9007199254740993" });
		expect((await openBatch(f)).transfers.map((x) => x.amount_minor)).toEqual(["9007199254740993"]);
	});

	it("rejects per-ID minor corruption even if the total still balances, and a missing minor", async () => {
		const f = ready();
		const { owner, editor, viewer, trip } = f;
		const id = await expense(f, { payer: viewer, shares: [[owner, 60], [editor, 40]] });
		const records = `select id from public.expense_participants where expense_id='${id}'`;
		expect(sql(`update public.expense_participant_minor set amount_minor=100-amount_minor
			where expense_participant_id in (${records}) returning 1`)).toBe("1\n1");
		for (const issue of ["currency_mismatch", "missing_minor"]) {
			if (issue === "missing_minor") {
				expect(sql(`delete from public.expense_participant_minor where expense_participant_id in (${records} limit 1)
					returning 1`)).toBe("1");
			}
			const book = await readBook(f);
			expect(book.reasons).toContain(issue);
			expect((await owner.client.rpc("preview_trip_settlement", { p_trip_id: trip.id })).error?.message).toBe("settlement_incomplete");
			const args = openArgs(f, book.revision);
			expect((await owner.client.rpc("open_settlement_batch", args)).error?.message).toBe("settlement_incomplete");
			expect(sql(`select count(*) from private.settlement_commands where request_id='${args.p_request_id}'`)).toBe("0");
		}
	});
}
