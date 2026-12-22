import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from "bun:test";
import { resolve } from "node:path";
import { z } from "zod";
import { createGlobalTripFixture, type GlobalTripActor, type GlobalTripFixture, LocalSqlSession, waitForBlockedTransactions,
	waitForStreamMatch } from "./global_trip_test_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import { lifecycleGuards, lifecycleRoles } from "./settlement_lifecycle_guards";
import { draftRetention } from "./settlement_draft_retention";
import { cancelArgs, confirmArgs, expense, openBatch, readBook, result, sql, success } from "./settlement_batch_support";

const port = 18086;
let edge: ReturnType<typeof Bun.spawn> | undefined;

function edgeRunning() {
	return edge !== undefined && edge.exitCode === null && edge.signalCode === null;
}

async function ensureEdge() {
	// Bun terminates test children on timeout. A signalled child can still have
	// a null exitCode. Replace it only between cases, never replay a request.
	if (edgeRunning()) return;
	const status = readLocalSupabaseStatus();
	const child = Bun.spawn(["deno", "run", "--cached-only", "--frozen-lockfile", "--allow-env",
		`--allow-net=127.0.0.1:${port},${status.apiUrl.host}`,
		"supabase/functions/delete-trip-private/index.ts"], {
		cwd: resolve(import.meta.dir, "../../.."), stdout: "pipe", stderr: "pipe",
		env: { ...process.env, SUPABASE_URL: status.apiUrl.href, PORT: String(port),
			SUPABASE_ANON_KEY: status.anonKey, SUPABASE_SERVICE_ROLE_KEY: status.serviceRoleKey },
	});
	edge = child;
	try {
		await waitForStreamMatch(child.stderr, /^Listening on https?:\/\/\S+/m, 30_000, "edge_start");
	} catch (error) {
		await stopEdge();
		throw error;
	}
}

async function stopEdge() {
	if (!edge) return;
	if (edgeRunning()) edge.kill();
	await edge.exited;
	edge = undefined;
}

async function request(actor: GlobalTripActor, body: Record<string, string>) {
	const token = (await actor.client.auth.getSession()).data.session?.access_token;
	if (!token) throw new TypeError("fixture_session");
	return () => fetch(`http://127.0.0.1:${port}`, {
		method: "POST", redirect: "error", body: JSON.stringify(body),
		headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
	});
}

lifecycleRoles();
describe("settlement lifecycle", () => {
	let fixture: GlobalTripFixture | undefined;
	function current() {
		if (!fixture) throw new TypeError("missing_lifecycle_fixture");
		return fixture;
	}

	beforeAll(ensureEdge, 60_000);
	beforeEach(async () => {
		await ensureEdge();
		fixture = await createGlobalTripFixture();
	});
	afterEach(async () => {
		const used = current();
		fixture = undefined;
		expect(await used.cleanup()).toBe(0);
	});
	afterAll(stopEdge, 60_000);

	lifecycleGuards(request, current);
	draftRetention(current);

	it("erase-and-preserve: a v2 participant can erase without deleting another author's principal", async () => {
		const f = current().ready();
		const id = await expense(f, { payer: f.owner, shares: [[f.viewer, 60], [f.editor, 40]] });
		const erase = await request(f.viewer, { action: "erase_account" });
		expect((await readBook(f)).complete).toBeTrue();
		const summary = () => success(f.owner, "trip_currency_summary", { p_trip_id: f.trip.id });
		expect(await summary()).toEqual([{ base_currency: "KRW", draft_count: 0, confirmed_total_minor: 100, is_complete: true }]);
		expect((await f.viewer.client.from("push_subscriptions").insert({
			user_id: f.viewer.id, endpoint: crypto.randomUUID(), p256dh: "qa", auth: "qa",
		})).error).toBeNull();
		const response = await erase();
		expect(response.status).toBe(200);
		expect((await erase()).status).toBe(200);
		expect(await summary()).toEqual([{ base_currency: "KRW", draft_count: 0, confirmed_total_minor: 100, is_complete: false }]);
		expect(await readBook(f)).toMatchObject({ complete: false, confirmed_total_minor: "100", pending: { share_count: 0 } });
		expect(sql(`select count(*),sum(m.amount_minor) from expense_participants p join expense_participant_minor m
			on m.expense_participant_id=p.id where p.expense_id='${id}'`)).toBe("1|40");
		expect(sql(`select count(*) from private.currency_expense_idempotency where payload::text like '%${f.viewer.id}%'`)).toBe("0");
		expect(sql(`select (select count(*) from auth.users where id='${f.viewer.id}'),
			(select count(*) from public.push_subscriptions where user_id='${f.viewer.id}'),
			(select count(*) from private.account_erasure_jobs where subject_id='${f.viewer.id}' and status='completed')`)).toBe("0|0|1");
	});

	it("erase-and-preserve: only the removed author's batch enters review; direct receipts and gross history stay fixed", async () => {
		const f = current().ready();
		const { owner, editor, viewer } = f;
		const lost = await expense(f, { author: editor, payer: owner, shares: [[viewer, 70]] });
		const kept = await expense(f, { payer: owner, shares: [[viewer, 30]] });
		const b = await openBatch(f);
		const [route] = b.transfers;
		const closed = result.parse(await success(owner, "confirm_settlement_transfer", confirmArgs(b, route.transfer_id)));
		const stop = result.parse(await success(owner, "request_batch_cancel", cancelArgs(closed)));
		const erase = await request(editor, { action: "erase_account" });
		expect((await erase()).status).toBe(200);
		const book = await readBook(f);
		expect(book).toMatchObject({ confirmed_total_minor: "30", complete: false, pending: { share_count: 0 },
			active_batch: { status: "review", review_reason: "account_erased", can_cancel: false,
				outstanding_minor: "100", expense_ids: [lost, kept].sort(), remaining_transfers: [],
				transfers: [{ amount_minor: "100", received_by: owner.id, can_reverse: false }] } });
		const active = book.active_batch;
		if (!active) throw new TypeError("missing_history");
		expect(active.batch_version).not.toBe(stop.batch_version);
		expect((await owner.client.rpc("ack_batch_reversal", {
			...confirmArgs(active, route.transfer_id), p_reason: "returned",
		})).error?.message).toBe("batch_review");
		expect(sql(`select count(*),sum(amount_minor) from private.settlement_batch_shares
			where batch_id='${b.batch_id}' and released_at is null`)).toBe("2|100");
		expect(sql(`select is_settled,settled_at is null from expense_participants where expense_id='${kept}'`)).toBe("f|t");
	});

	it("erase-and-preserve: payer FK repair never creates a receivable; drafts and raw requests disappear", async () => {
		const f = current().ready();
		const { owner, editor, viewer } = f;
		const id = await expense(f, { payer: editor, shares: [[viewer, 75]] });
		const draft = await success(owner, "save_expense_currency_draft", {
			p_trip_id: f.trip.id, p_schedule_id: null, p_place_id: null, p_title: "draft",
			p_original_amount_minor: 30, p_original_currency: "USD", p_paid_by: editor.id,
			p_expense_date: "2026-09-01", p_memo: "{}", p_usage_type: "shared",
			p_participant_ids: [viewer.id], p_idempotency_key: crypto.randomUUID(),
		});
		const erase = await request(editor, { action: "erase_account" });
		expect((await erase()).status).toBe(200);
		expect(sql(`select count(*) from expense_currency_drafts where id='${z.uuid().parse(draft)}'`)).toBe("0");
		const book = await readBook(f);
		expect(book).toMatchObject({ complete: false, confirmed_total_minor: "75", pending: { outstanding_minor: "0" } });
		expect(book.balances.every(x => x.net_minor === "0")).toBeTrue();
		expect(await success(owner, "trip_expense_detail", { p_trip_id: f.trip.id, p_expense_id: id }))
			.toMatchObject({ paid_by: owner.id, settlement_kind: "review", can_confirm_direct_receipt: false });
		expect((await owner.client.rpc("set_direct_receipt", { p_expense_id: id, p_user_id: viewer.id,
			p_received: true, p_expected_revision: book.revision, p_request_id: crypto.randomUUID() })).error?.message)
			.toBe("expense_locked");
	});

	it("erase-and-preserve: an FX confirmer is not a debtor; interruption before Auth retries on the same account job", async () => {
		const f = current().ready();
		const { owner, viewer, editor } = f;
		const id = await expense(f, { payer: viewer, shares: [[owner, 100]] });
		await success(editor, "update_expense_v2_amounts", {
			p_expense_id: id, p_original_amount_minor: 100, p_original_currency: "USD", p_base_amount_minor: 100,
			p_fx_to_base: 100, p_fx_kind: "manual_actual", p_provider: null, p_quoted_at: null, p_rate_date: null,
			p_fetched_at: null, p_participant_ids: [owner.id], p_participant_amounts_minor: [100],
		});
		const opened = await openBatch(f);
		const erase = await request(editor, { action: "erase_account" });
		const token = (await editor.client.auth.getSession()).data.session?.access_token;
		if (!token) throw new TypeError("fixture_session");
		const job = z.uuid().parse((await f.admin.rpc("request_account_erasure_service", {
			p_subject_id: editor.id, p_retry_capability_hash: new Bun.CryptoHasher("sha256").update(token).digest("hex"),
		})).data);
		const first = { p_job_id: job, p_subject_id: editor.id, p_action: "claim", p_attempt: 0 };
		expect((await f.admin.rpc("account_erasure_step", first)).data).toBe(1);
		expect((await erase()).status).toBe(500);
		expect(sql(`update private.account_erasure_jobs set lease_until=now()-interval '1 second'
			where id='${job}' returning status`)).toBe("running");
		expect((await erase()).status).toBe(200);
		expect(sql(`select status,attempt from private.account_erasure_jobs where id='${job}'`)).toBe("completed|2");
		expect(sql(`select confirmed_by is null,base_amount_minor from expense_currency_ledger where expense_id='${id}'`)).toBe("t|100");
		expect((await readBook(f, viewer)).active_batch).toMatchObject({
			batch_id: opened.batch_id, status: "open", transfers: [{ can_confirm: true }],
		});
	});

	it("orphaned-running: departure races receipt; rejoin and reversal require fresh versions and exact recipient", async () => {
		const f = current().ready();
		const { owner, editor, viewer } = f;
		const id = await expense(f, { payer: viewer, shares: [[editor, 50]] });
		const b = await openBatch(f);
		const transfer = b.transfers[0].transfer_id;
		const args = confirmArgs(b, transfer);
		const session = await LocalSqlSession.open();
		try {
			await session.send(`begin; set local role authenticated; set local request.jwt.claim.sub='${editor.id}';
				delete from trip_members where trip_id='${f.trip.id}' and user_id='${editor.id}' returning 'LEFT:'||pg_backend_pid();`);
			const pid = Number((await session.waitFor(/^LEFT:(\d+)$/m)).match[1]);
			const receipt = Promise.resolve(viewer.client.rpc("confirm_settlement_transfer", args));
			const blocked = await waitForBlockedTransactions(pid, 1);
			expect(sql(`select ${pid}=any(pg_blocking_pids(${blocked[0].backendPid}))`)).toBe("t");
			await session.close(true);
			expect((await receipt).error?.message).toBe("batch_review");
		} finally {
			await session.close();
		}
		expect((await readBook(f)).active_batch).toMatchObject({ review_reason: "departed", remaining_transfers: [], can_cancel: false });
		const join = async () => {
			expect((await owner.client.from("trip_members").insert({ trip_id: f.trip.id, user_id: editor.id,
				status: "accepted", role: "editor" })).error).toBeNull();
			const batch = (await readBook(f)).active_batch;
			if (!batch) throw new TypeError("missing_rejoin");
			return batch;
		};
		const restored = await join();
		expect((await viewer.client.rpc("confirm_settlement_transfer", args)).error?.message).toBe("stale");
		const closed = result.parse(await success(viewer, "confirm_settlement_transfer", confirmArgs(restored, transfer)));
		const stop = result.parse(await success(owner, "request_batch_cancel", cancelArgs(closed)));
		const kick = await owner.client.from("trip_members").delete().eq("trip_id", f.trip.id).eq("user_id", editor.id).select("user_id");
		expect(kick.data).toEqual([{ user_id: editor.id }]);
		const old = { ...confirmArgs(stop, transfer), p_reason: "returned" };
		expect((await viewer.client.rpc("ack_batch_reversal", old)).error?.message).toBe("batch_review");
		const retry = await join();
		expect((await viewer.client.rpc("ack_batch_reversal", old)).error?.message).toBe("stale");
		const ack = { ...confirmArgs(retry, transfer), p_reason: "returned" };
		expect((await owner.client.rpc("ack_batch_reversal", ack)).error?.message).toBe("transfer_denied");
		const reversed = await success(viewer, "ack_batch_reversal", ack);
		expect(await success(viewer, "ack_batch_reversal", ack)).toEqual(reversed);
		expect((await readBook(f)).pending).toMatchObject({ share_count: 1, expense_ids: [id], outstanding_minor: "50" });
		expect(sql(`select count(*) from private.settlement_events where batch_id='${b.batch_id}'`)).toBe("4");
	});

	it("orphaned-running: concurrent Edge retries reclaim once after a worker disappears", async () => {
		const f = current().ready();
		const key = crypto.randomUUID();
		const args = { p_trip_id: f.trip.id, p_idempotency_key: key };
		const erase = await request(f.owner, { action: "delete_trip", tripId: f.trip.id, idempotencyKey: key });
		expect(await success(f.owner, "claim_trip_deletion", args)).toMatchObject([{ claimed: true }]);
		expect(await success(f.owner, "claim_trip_deletion", args)).toMatchObject([{ claimed: false }]);
		sql(`update private.trip_deletion_jobs set lease_until=now()-interval '1 day' where trip_id='${f.trip.id}'`);
		const replies = await Promise.all([erase(), erase()]);
		expect(replies.map(x => x.status)).toEqual([200, 200]);
		expect(sql(`select status,attempt from private.trip_deletion_jobs where trip_id='${f.trip.id}'`)).toBe("completed|2");
	});
});
