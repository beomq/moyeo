import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { PostgrestError } from "@supabase/supabase-js";
import {
	GLOBAL_TRIP_TEST_DATA,
	GlobalTripFixture,
	LocalSqlSession,
	runLocalSql,
	type ReadyGlobalTripFixture,
} from "./global_trip_test_support";
import { EventDrivenLockObserver } from "./event_driven_lock_observer";

type CaseTrip = { readonly id: string };

function requireUuid(value: unknown): string {
	expect(typeof value).toBe("string");
	if (typeof value !== "string") throw new TypeError("expected_uuid");
	return value;
}

function requireError(error: PostgrestError | null): PostgrestError {
	expect(error).not.toBeNull();
	if (error === null) throw new TypeError("expected_postgrest_error");
	return error;
}

function referenceExpensePayload(
	trip: CaseTrip,
	ready: ReadyGlobalTripFixture,
): Record<string, unknown> {
	return {
		p_trip_id: trip.id,
		p_schedule_id: null,
		p_place_id: null,
		p_title: `currency-integrity-${crypto.randomUUID()}`,
		p_original_amount_minor: 10_000,
		p_original_currency: "CHF",
		p_base_amount_minor: 170_000,
		p_fx_to_base: 1_700,
		p_fx_kind: "reference",
		p_provider: "integrity-reference",
		p_quoted_at: "2026-08-31T12:00:00.000Z",
		p_rate_date: "2026-08-31",
		p_fetched_at: "2026-08-31T12:00:01.000Z",
		p_paid_by: ready.owner.id,
		p_expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
		p_memo: "{}",
		p_usage_type: "shared",
		p_participant_ids: [ready.owner.id],
		p_participant_amounts_minor: [170_000],
		p_idempotency_key: crypto.randomUUID(),
	};
}

describe("global trip currency integrity", () => {
	const fixture = new GlobalTripFixture();
	const extraUserIds: string[] = [];

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		const ready = fixture.ready();
		expect(await fixture.cleanup()).toBe(0);
		for (const userId of extraUserIds) {
			const deleted = await ready.admin.auth.admin.deleteUser(userId);
			expect(deleted.error === null || deleted.error.code === "user_not_found").toBeTrue();
		}
	}, 60_000);

	async function createCaseTrip(): Promise<CaseTrip> {
		const ready = fixture.ready();
		const id = crypto.randomUUID();
		await fixture.trackTrip(id);
		const tripWrite = await ready.admin.from("trips").insert({
			id,
			title: `${ready.runId}-currency-integrity-${crypto.randomUUID()}`,
			start_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			end_date: GLOBAL_TRIP_TEST_DATA.trip.endDate,
			base_currency: "KRW",
			created_by: ready.owner.id,
		});
		expect(tripWrite.error).toBeNull();
		const memberWrite = await ready.admin.from("trip_members").insert([
			{
				trip_id: id,
				user_id: ready.owner.id,
				role: "owner",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: id,
				user_id: ready.editor.id,
				role: "editor",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: id,
				user_id: ready.viewer.id,
				role: "viewer",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
		]);
		expect(memberWrite.error).toBeNull();
		return { id };
	}

	async function insertPrivateLegacyExpense(trip: CaseTrip): Promise<string> {
		const ready = fixture.ready();
		const expenseId = crypto.randomUUID();
		const expenseWrite = await ready.editor.client.from("expenses").insert({
			id: expenseId,
			trip_id: trip.id,
			title: `private-legacy-${crypto.randomUUID()}`,
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.editor.id,
			split_type: "equal",
			expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			created_by: ready.editor.id,
			usage_type: "individual",
			visibility: "private",
			memo: JSON.stringify({
				payerType: "personal",
				usageType: "private",
				isDeposit: false,
				isRequest: false,
			}),
		});
		expect(expenseWrite.error).toBeNull();
		return expenseId;
	}

	it("blocks owner relabeling when the only history is another member's private legacy expense", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const expenseId = await insertPrivateLegacyExpense(trip);

		const invisible = await ready.owner.client
			.from("expenses")
			.select("id")
			.eq("id", expenseId);
		expect(invisible.error).toBeNull();
		expect(invisible.data).toEqual([]);

		const relabeled = await ready.owner.client
			.from("trips")
			.update({ base_currency: "EUR" })
			.eq("id", trip.id);
		expect(requireError(relabeled.error).message).toContain(
			"base_currency_review_required",
		);
		const retained = await ready.admin
			.from("trips")
			.select("base_currency")
			.eq("id", trip.id)
			.single();
		expect(retained.error).toBeNull();
		expect(retained.data).toEqual({ base_currency: "KRW" });
	});

	it("rejects preview of hidden private history without creating owner-readable snapshots", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const expenseId = await insertPrivateLegacyExpense(trip);
		const preview = await ready.owner.client.rpc(
			"preview_trip_base_currency_change",
			{ p_trip_id: trip.id, p_new_base_currency: "EUR", p_rates: {} },
		);
		expect(requireError(preview.error).message).toContain(
			"base_currency_review_private_history",
		);
		const [reviews, snapshots] = await Promise.all([
			ready.owner.client.from("base_currency_change_reviews").select("id").eq("trip_id", trip.id),
			ready.owner.client.from("base_currency_change_review_expenses").select("expense_id").eq("expense_id", expenseId),
		]);
		expect(reviews.error).toBeNull();
		expect(reviews.data).toEqual([]);
		expect(snapshots.error).toBeNull();
		expect(snapshots.data).toEqual([]);
	});

	it("denies currency writes to outsiders and revalidates membership before finalization", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const created = await ready.owner.client.rpc("create_expense_v2", referenceExpensePayload(trip, ready));
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const draftPayload = {
			p_trip_id: trip.id, p_schedule_id: null, p_place_id: null,
			p_title: `integrity-draft-${crypto.randomUUID()}`,
			p_original_amount_minor: 10_000, p_original_currency: "CHF",
			p_paid_by: ready.owner.id, p_expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			p_memo: "{}", p_usage_type: "shared", p_participant_ids: [ready.owner.id],
			p_idempotency_key: crypto.randomUUID(),
		};
		const saved = await ready.editor.client.rpc("save_expense_currency_draft", draftPayload);
		expect(saved.error).toBeNull();
		const draftId = requireUuid(saved.data);
		const updatePayload = {
			p_expense_id: expenseId, p_original_amount_minor: 10_000,
			p_original_currency: "CHF", p_base_amount_minor: 180_000,
			p_fx_to_base: 1_800, p_fx_kind: "manual_actual", p_provider: null,
			p_quoted_at: null, p_rate_date: null, p_fetched_at: null,
			p_participant_ids: [ready.owner.id], p_participant_amounts_minor: [180_000],
		};

		const outsiderCreate = await ready.outsider.client.rpc("create_expense_v2", referenceExpensePayload(trip, ready));
		const outsiderDraft = await ready.outsider.client.rpc("save_expense_currency_draft", {
			...draftPayload, p_title: `outsider-draft-${crypto.randomUUID()}`, p_idempotency_key: crypto.randomUUID(),
		});
		const outsiderUpdate = await ready.outsider.client.rpc("update_expense_v2_amounts", updatePayload);
		const revoked = await ready.admin.from("trip_members").delete()
			.eq("trip_id", trip.id).eq("user_id", ready.editor.id);
		expect(revoked.error).toBeNull();
		const revokedCreate = await ready.editor.client.rpc("create_expense_v2", referenceExpensePayload(trip, ready));
		const revokedDraft = await ready.editor.client.rpc("save_expense_currency_draft", {
			...draftPayload, p_title: `revoked-draft-${crypto.randomUUID()}`, p_idempotency_key: crypto.randomUUID(),
		});
		const revokedUpdate = await ready.editor.client.rpc("update_expense_v2_amounts", {
			...updatePayload, p_base_amount_minor: 190_000, p_fx_to_base: 1_900,
			p_participant_amounts_minor: [190_000],
		});
		const revokedFinalize = await ready.editor.client.rpc("finalize_expense_currency_draft", {
			p_draft_id: draftId, p_base_amount_minor: 170_000, p_fx_to_base: 1_700,
			p_fx_kind: "reference", p_provider: "integrity-reference",
			p_quoted_at: "2026-08-31T12:00:00.000Z", p_rate_date: "2026-08-31",
			p_fetched_at: "2026-08-31T12:00:01.000Z", p_participant_amounts_minor: [170_000],
		});

		for (const [result, code] of [
			[outsiderCreate, "expense_create_denied"],
			[outsiderDraft, "expense_draft_denied"],
			[outsiderUpdate, "expense_update_denied"],
			[revokedCreate, "expense_create_denied"],
			[revokedDraft, "expense_draft_denied"],
			[revokedUpdate, "expense_update_denied"],
			[revokedFinalize, "expense_draft_denied"],
		] as const) {
			expect(requireError(result.error).message).toContain(code);
		}
	});

	it("rejects unrelated nested-trigger deletion of a v2 participant", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const created = await ready.owner.client.rpc("create_expense_v2", referenceExpensePayload(trip, ready));
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const participant = await ready.admin.from("expense_participants")
			.select("id").eq("expense_id", expenseId).single();
		expect(participant.error).toBeNull();
		const participantId = requireUuid(participant.data?.id);

		const nestedDelete = runLocalSql(`
			begin;
			create temp table nested_currency_delete_probe(id integer);
			grant insert on nested_currency_delete_probe to authenticated;
			create function pg_temp.delete_currency_participant()
			returns trigger language plpgsql security invoker set search_path=pg_catalog,public as $$
			begin
				delete from public.expense_participants where id='${participantId}';
				return new;
			end $$;
			create trigger nested_currency_delete
			after insert on nested_currency_delete_probe
			for each row execute function pg_temp.delete_currency_participant();
			set local role authenticated;
			set local request.jwt.claim.sub='${ready.owner.id}';
			do $$
			begin
				begin
					insert into nested_currency_delete_probe values(1);
					raise exception 'nested_delete_unexpectedly_allowed';
				exception when others then
					if sqlerrm <> 'expense_v2_rpc_required' then raise; end if;
				end;
			end $$;
			rollback;
		`);
		expect(nestedDelete.succeeded).toBeTrue();
		const retained = await ready.admin.from("expense_participants")
			.select("id").eq("id", participantId).single();
		expect(retained.error).toBeNull();
		expect(retained.data).toEqual({ id: participantId });
	});

	it("allows parent cascade and service account erasure to remove v2 participants", async () => {
		const ready = fixture.ready();
		const cascadeTrip = await createCaseTrip();
		const cascadeCreated = await ready.owner.client.rpc(
			"create_expense_v2",
			referenceExpensePayload(cascadeTrip, ready),
		);
		expect(cascadeCreated.error).toBeNull();
		const cascadeExpenseId = requireUuid(cascadeCreated.data);
		const parentDelete = await ready.owner.client.from("expenses")
			.delete().eq("id", cascadeExpenseId);
		expect(parentDelete.error).toBeNull();
		const cascadeResidue = await ready.admin.from("expense_participants")
			.select("id", { count: "exact", head: true }).eq("expense_id", cascadeExpenseId);
		expect(cascadeResidue.error).toBeNull();
		expect(cascadeResidue.count).toBe(0);

		const actorCreated = await ready.admin.auth.admin.createUser({
			email: `currency-erasure-${crypto.randomUUID()}@example.invalid`,
			password: crypto.randomUUID(),
			email_confirm: true,
		});
		expect(actorCreated.error).toBeNull();
		const actor = actorCreated.data.user;
		if (actor === null) throw new TypeError("currency_erasure_actor_missing");
		extraUserIds.push(actor.id);
		const retainedTrip = await createCaseTrip();
		const membership = await ready.admin.from("trip_members").insert({
			trip_id: retainedTrip.id, user_id: actor.id, role: "viewer",
			status: "accepted", joined_at: new Date().toISOString(),
		});
		expect(membership.error).toBeNull();
		const retainedCreated = await ready.owner.client.rpc("create_expense_v2", {
			...referenceExpensePayload(retainedTrip, ready),
			p_participant_ids: [ready.owner.id, actor.id],
			p_participant_amounts_minor: [85_000, 85_000],
		});
		expect(retainedCreated.error).toBeNull();
		const retainedExpenseId = requireUuid(retainedCreated.data);

		const reconciled = await ready.admin.rpc("reconcile_account_erasure_expenses", {
			p_subject_id: actor.id,
		});
		expect(reconciled.error).toBeNull();
		expect(reconciled.data).toBe(true);
		const erasedParticipant = await ready.admin.from("expense_participants")
			.select("id").eq("expense_id", retainedExpenseId).eq("user_id", actor.id);
		expect(erasedParticipant.error).toBeNull();
		expect(erasedParticipant.data).toEqual([]);
		const erased = await ready.admin.auth.admin.deleteUser(actor.id);
		expect(erased.error).toBeNull();
		if (erased.error === null) extraUserIds.splice(extraUserIds.indexOf(actor.id), 1);
		const retainedExpense = await ready.admin.from("expenses")
			.select("id,created_by,paid_by").eq("id", retainedExpenseId).single();
		expect(retainedExpense.error).toBeNull();
		expect(retainedExpense.data).toEqual({
			id: retainedExpenseId, created_by: ready.owner.id, paid_by: ready.owner.id,
		});
	});

	it("serializes amount updates behind conversion before reading the current base", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const created = await ready.owner.client.rpc("create_expense_v2", referenceExpensePayload(trip, ready));
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const preview = await ready.owner.client.rpc("preview_trip_base_currency_change", {
			p_trip_id: trip.id,
			p_new_base_currency: "EUR",
			p_rates: {
				CHF: {
					fx_to_new_base: 0.5, fx_kind: "reference", provider: "integrity-conversion",
					quoted_at: "2026-08-31T12:00:00.000Z", rate_date: "2026-08-31",
					fetched_at: "2026-08-31T12:00:01.000Z",
				},
			},
		});
		expect(preview.error).toBeNull();
		const reviewId = requireUuid(preview.data);
		const observer = await EventDrivenLockObserver.open([
			"public.apply_trip_base_currency_change(uuid)",
			"public.update_expense_v2_amounts(uuid,bigint,text,bigint,numeric,text,text,timestamp with time zone,date,timestamp with time zone,uuid[],bigint[])",
		]);
		const lock = await LocalSqlSession.open();
		const apply = await LocalSqlSession.open();
		const update = await LocalSqlSession.open();
		const lockSignal = `CURRENCY_TRIP_LOCKED_${crypto.randomUUID()}`;
		const applyEntrySignal = `CURRENCY_APPLY_ENTERED_${crypto.randomUUID()}`;
		const applyResultSignal = `CURRENCY_APPLY_RESULT_${crypto.randomUUID()}`;
		const updateEntrySignal = `CURRENCY_UPDATE_ENTERED_${crypto.randomUUID()}`;
		const updateResultSignal = `CURRENCY_UPDATE_RESULT_${crypto.randomUUID()}`;
		try {
			const lockEntered = lock.waitFor(new RegExp(`^${lockSignal}$`, "m"));
			await lock.send(
				`begin; select id from public.trips where id = '${trip.id}' for update; select '${lockSignal}';`,
			);
			await lockEntered;

			const applyEntered = apply.waitFor(
				new RegExp(`^${applyEntrySignal}:(\\d+)$`, "m"),
			);
			await apply.send(`
				begin;
				set local role authenticated;
				select set_config('request.jwt.claim.sub', '${ready.owner.id}', true);
				select set_config('request.jwt.claim.role', 'authenticated', true);
				select '${applyEntrySignal}:' || pg_backend_pid();
				select '${applyResultSignal}:' || public.apply_trip_base_currency_change('${reviewId}');
			`);
			const applyEntry = await applyEntered;
			const applyPid = Number(applyEntry.match[1]);
			const applyBlocked = await observer.waitForLockWait({
				backendPid: applyPid,
				functionName: "apply_trip_base_currency_change",
			});
			expect(applyBlocked.backendPid).toBe(applyPid);
			const applyFunctionWaits = await observer.waitForFunctionLockWaits({
				functionName: "apply_trip_base_currency_change",
				minimumDistinctPids: 1,
			});
			expect(applyFunctionWaits.map(({ backendPid }) => backendPid)).toContain(applyPid);

			const updateEntered = update.waitFor(
				new RegExp(`^${updateEntrySignal}:(\\d+)$`, "m"),
			);
			await update.send(`
				begin;
				set local role authenticated;
				select set_config('request.jwt.claim.sub', '${ready.editor.id}', true);
				select set_config('request.jwt.claim.role', 'authenticated', true);
				select '${updateEntrySignal}:' || pg_backend_pid();
				select '${updateResultSignal}:' || public.update_expense_v2_amounts(
					'${expenseId}', 10000, 'CHF', 6000, 0.6, 'reference',
					'integrity-post-conversion', '2026-08-31T12:00:00.000Z',
					'2026-08-31', '2026-08-31T12:00:01.000Z',
					array['${ready.owner.id}']::uuid[], array[6000]::bigint[]
				);
			`);
			const updateEntry = await updateEntered;
			const updatePid = Number(updateEntry.match[1]);
			const updateBlocked = await observer.waitForLockWait({
				backendPid: updatePid,
				functionName: "update_expense_v2_amounts",
			});
			expect(updateBlocked.backendPid).toBe(updatePid);
			const updateFunctionWaits = await observer.waitForFunctionLockWaits({
				functionName: "update_expense_v2_amounts",
				minimumDistinctPids: 1,
			});
			expect(updateFunctionWaits.map(({ backendPid }) => backendPid)).toContain(updatePid);
			await lock.close(true);

			const applied = await apply.waitFor(
				new RegExp(`^${applyResultSignal}:true$`, "m"),
			);
			expect(applied.match[0]).toBe(`${applyResultSignal}:true`);
			await apply.close(true);
			const updated = await update.waitFor(
				new RegExp(`^${updateResultSignal}:${expenseId}$`, "m"),
			);
			expect(updated.match[0]).toBe(`${updateResultSignal}:${expenseId}`);
			await update.close(true);
		} finally {
			const sessionClosures = await Promise.allSettled([
				lock.close(),
				apply.close(),
				update.close(),
			]);
			await observer.close();
			const failedClosure = sessionClosures.find(
				(result): result is PromiseRejectedResult => result.status === "rejected",
			);
			if (failedClosure !== undefined) throw failedClosure.reason;
		}
		const ledger = await ready.admin.from("expense_currency_ledger")
			.select("base_currency,base_amount_minor,fx_to_base,provider").eq("expense_id", expenseId).single();
		expect(ledger.error).toBeNull();
		expect(ledger.data).toEqual({
			base_currency: "EUR", base_amount_minor: 6_000, fx_to_base: 0.6,
			provider: "integrity-post-conversion",
		});
	}, 30_000);

	it("rejects a review after lifecycle deletion removes one snapshotted participant", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const created = await ready.owner.client.rpc("create_expense_v2", {
			...referenceExpensePayload(trip, ready),
			p_participant_ids: [ready.owner.id, ready.viewer.id],
			p_participant_amounts_minor: [85_000, 85_000],
		});
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);
		const preview = await ready.owner.client.rpc("preview_trip_base_currency_change", {
			p_trip_id: trip.id,
			p_new_base_currency: "EUR",
			p_rates: {
				CHF: {
					fx_to_new_base: 0.5, fx_kind: "reference", provider: "integrity-conversion",
					quoted_at: "2026-08-31T12:00:00.000Z", rate_date: "2026-08-31",
					fetched_at: "2026-08-31T12:00:01.000Z",
				},
			},
		});
		expect(preview.error).toBeNull();
		const reviewId = requireUuid(preview.data);
		const participant = await ready.admin.from("expense_participants")
			.select("id").eq("expense_id", expenseId).eq("user_id", ready.viewer.id).single();
		expect(participant.error).toBeNull();
		const participantId = requireUuid(participant.data?.id);
		const deleted = runLocalSql(`
			begin;
			set local role expense_currency_writer_20260911;
			delete from public.expense_participants where id='${participantId}';
			commit;
		`);
		expect(deleted.succeeded).toBeTrue();
		const remaining = await ready.admin.from("expense_participants")
			.select("user_id").eq("expense_id", expenseId).order("user_id");
		expect(remaining.error).toBeNull();
		expect(remaining.data).toEqual([{ user_id: ready.owner.id }]);

		const applied = await ready.owner.client.rpc("apply_trip_base_currency_change", {
			p_review_id: reviewId,
		});
		expect(requireError(applied.error).message).toContain("base_currency_review_stale");
		const [tripAfter, ledgerAfter, reviewAfter] = await Promise.all([
			ready.admin.from("trips").select("base_currency").eq("id", trip.id).single(),
			ready.admin.from("expense_currency_ledger").select("base_currency,base_amount_minor").eq("expense_id", expenseId).single(),
			ready.admin.from("base_currency_change_reviews").select("status").eq("id", reviewId).single(),
		]);
		expect(tripAfter.data).toEqual({ base_currency: "KRW" });
		expect(ledgerAfter.data).toEqual({ base_currency: "KRW", base_amount_minor: 170_000 });
		expect(reviewAfter.data).toEqual({ status: "pending" });
	});

	it("retains a manual FX snapshot when its attribution-only confirmer is erased", async () => {
		const ready = fixture.ready();
		const trip = await createCaseTrip();
		const created = await ready.owner.client.rpc(
			"create_expense_v2",
			referenceExpensePayload(trip, ready),
		);
		expect(created.error).toBeNull();
		const expenseId = requireUuid(created.data);

		const promoted = await ready.admin.from("trip_members").update({ role: "editor" })
			.eq("trip_id", trip.id).eq("user_id", ready.viewer.id);
		expect(promoted.error).toBeNull();
		const updated = await ready.viewer.client.rpc("update_expense_v2_amounts", {
			p_expense_id: expenseId,
			p_original_amount_minor: 10_000,
			p_original_currency: "CHF",
			p_base_amount_minor: 180_000,
			p_fx_to_base: 1_800,
			p_fx_kind: "manual_actual",
			p_provider: null,
			p_quoted_at: null,
			p_rate_date: null,
			p_fetched_at: null,
			p_participant_ids: [ready.owner.id],
			p_participant_amounts_minor: [180_000],
		});
		expect(updated.error).toBeNull();
		expect(updated.data).toBe(expenseId);

		const [expenseBefore, ledgerBefore] = await Promise.all([
			ready.admin
				.from("expenses")
				.select("id,created_by,paid_by,total_amount,currency,fx_rate,amount_base")
				.eq("id", expenseId)
				.single(),
			ready.admin
				.from("expense_currency_ledger")
				.select("expense_id,original_amount_minor,original_currency,base_amount_minor,base_currency,fx_to_base,fx_kind,provider,quoted_at,rate_date,fetched_at,confirmed_by,confirmed_at")
				.eq("expense_id", expenseId)
				.single(),
		]);
		expect(expenseBefore.error).toBeNull();
		expect(expenseBefore.data).toMatchObject({
			id: expenseId,
			created_by: ready.owner.id,
			paid_by: ready.owner.id,
			total_amount: 100,
			currency: "CHF",
			fx_rate: 1_800,
			amount_base: 180_000,
		});
		expect(ledgerBefore.error).toBeNull();
		if (ledgerBefore.data === null) throw new TypeError("ledger_before_missing");
		expect(ledgerBefore.data).toMatchObject({
			expense_id: expenseId,
			original_amount_minor: 10_000,
			original_currency: "CHF",
			base_amount_minor: 180_000,
			base_currency: "KRW",
			fx_to_base: 1_800,
			fx_kind: "manual_actual",
			provider: null,
			quoted_at: null,
			rate_date: null,
			fetched_at: null,
			confirmed_by: ready.viewer.id,
		});

		const deleted = await ready.admin.auth.admin.deleteUser(ready.viewer.id);
		expect(deleted.error).toBeNull();

		const [expenseAfter, ledgerAfter] = await Promise.all([
			ready.admin
				.from("expenses")
				.select("id,created_by,paid_by,total_amount,currency,fx_rate,amount_base")
				.eq("id", expenseId)
				.single(),
			ready.admin
				.from("expense_currency_ledger")
				.select("expense_id,original_amount_minor,original_currency,base_amount_minor,base_currency,fx_to_base,fx_kind,provider,quoted_at,rate_date,fetched_at,confirmed_by,confirmed_at")
				.eq("expense_id", expenseId)
				.single(),
		]);
		expect(expenseAfter.error).toBeNull();
		expect(expenseAfter.data).toEqual(expenseBefore.data);
		expect(ledgerAfter.error).toBeNull();
		expect(ledgerAfter.data).toEqual({ ...ledgerBefore.data, confirmed_by: null });
	});
});
