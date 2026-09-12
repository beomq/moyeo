import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { EventDrivenLockObserver } from "./event_driven_lock_observer";
import {
	GLOBAL_TRIP_TEST_DATA,
	GlobalTripFixture,
	LocalSqlSession,
	type ReadyGlobalTripFixture,
} from "./global_trip_test_support";

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function requireUuid(value: unknown): string {
	expect(typeof value).toBe("string");
	if (typeof value !== "string") throw new TypeError("expected_uuid");
	expect(value).toMatch(UUID_PATTERN);
	return value;
}

function finalizeCall(draftId: string, baseAmountMinor: number): string {
	return `public.finalize_expense_currency_draft(
		'${draftId}'::uuid, ${baseAmountMinor}::bigint, 1700::numeric,
		'reference'::text, 'concurrent-finalization-test'::text,
		'2026-08-31T12:00:00Z'::timestamptz, '2026-08-31'::date,
		'2026-08-31T12:00:01Z'::timestamptz, array[${baseAmountMinor}]::bigint[]
	)`;
}

async function prepareFinalizer(
	session: LocalSqlSession,
	actorId: string,
	draftId: string,
	baseAmountMinor: number,
): Promise<number> {
	const pidMarker = `FINALIZER_PID_${crypto.randomUUID()}`;
	const pidReady = session.waitFor(new RegExp(`^${pidMarker}:(\\d+)$`, "m"));
	await session.send(`
		begin;
		set local role authenticated;
		select pg_catalog.set_config('request.jwt.claim.sub', '${actorId}', true);
		create function pg_temp.capture_finalize() returns text language plpgsql as $capture$
		begin
			return ${finalizeCall(draftId, baseAmountMinor)}::text;
		exception when others then
			return 'ERROR:' || sqlerrm;
		end
		$capture$;
		select '${pidMarker}:' || pg_catalog.pg_backend_pid();
	`);
	const ready = await pidReady;
	return Number(ready.match[1]);
}

describe("expense currency draft concurrent finalization", () => {
	const fixture = new GlobalTripFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	async function saveDraft(ready: ReadyGlobalTripFixture): Promise<string> {
		const saved = await ready.owner.client.rpc("save_expense_currency_draft", {
			p_trip_id: ready.trip.id,
			p_schedule_id: null,
			p_place_id: null,
			p_title: `concurrent-finalization-${crypto.randomUUID()}`,
			p_original_amount_minor: 10_000,
			p_original_currency: "CHF",
			p_paid_by: ready.owner.id,
			p_expense_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			p_memo: "{}",
			p_usage_type: "shared",
			p_participant_ids: [ready.owner.id],
			p_idempotency_key: crypto.randomUUID(),
		});
		expect(saved.error).toBeNull();
		return requireUuid(saved.data);
	}

	it("returns one immutable expense ID to overlapping finalization requests", async () => {
		const ready = fixture.ready();
		const draftId = await saveDraft(ready);
		const observer = await EventDrivenLockObserver.open([
			"public.finalize_expense_currency_draft(uuid,bigint,numeric,text,text,timestamptz,date,timestamptz,bigint[])",
		]);
		const blocker = await LocalSqlSession.open();
		const first = await LocalSqlSession.open();
		const second = await LocalSqlSession.open();
		const blockerMarker = `DRAFT_FINALIZE_BLOCKER_${crypto.randomUUID()}`;

		try {
			await blocker.send(`
				begin;
				select 1 from public.trips where id='${ready.trip.id}'::uuid for update;
				select '${blockerMarker}';
			`);
			await blocker.waitFor(new RegExp(`^${blockerMarker}$`, "m"));
			const [firstPid, secondPid] = await Promise.all([
				prepareFinalizer(first, ready.owner.id, draftId, 170_000),
				prepareFinalizer(second, ready.owner.id, draftId, 170_000),
			]);

			// Subscribe before submitting either RPC and release only after PostgreSQL
			// reports both backend PIDs actually waiting inside the function.
			const firstBlocked = observer.waitForLockWait({
				backendPid: firstPid,
				functionName: "finalize_expense_currency_draft",
			});
			const secondBlocked = observer.waitForLockWait({
				backendPid: secondPid,
				functionName: "finalize_expense_currency_draft",
			});
			await Promise.all([
				first.send("select 'RESULT:' || pg_temp.capture_finalize();"),
				second.send("select 'RESULT:' || pg_temp.capture_finalize();"),
			]);
			const blocked = await Promise.all([firstBlocked, secondBlocked]);
			expect(blocked.map((event) => event.backendPid).sort()).toEqual(
				[firstPid, secondPid].sort(),
			);

			await blocker.close(true);
			const complete = async (session: LocalSqlSession): Promise<string> => {
				const result = await session.waitFor(/^RESULT:(.+)$/m);
				await session.close(true);
				return result.match[1];
			};
			const [firstValue, secondValue] = await Promise.all([
				complete(first),
				complete(second),
			]);
			const firstExpenseId = requireUuid(firstValue);
			const secondExpenseId = requireUuid(secondValue);
			expect(secondExpenseId).toBe(firstExpenseId);

			const retry = await ready.owner.client.rpc("finalize_expense_currency_draft", {
				p_draft_id: draftId,
				p_base_amount_minor: 170_000,
				p_fx_to_base: 1_700,
				p_fx_kind: "reference",
				p_provider: "concurrent-finalization-test",
				p_quoted_at: "2026-08-31T12:00:00.000Z",
				p_rate_date: "2026-08-31",
				p_fetched_at: "2026-08-31T12:00:01.000Z",
				p_participant_amounts_minor: [170_000],
			});
			expect(retry.error).toBeNull();
			expect(retry.data).toBe(firstExpenseId);

			const [expenses, ledgers, drafts] = await Promise.all([
				ready.admin.from("expenses").select("id").eq("trip_id", ready.trip.id),
				ready.admin.from("expense_currency_ledger").select("expense_id").eq("expense_id", firstExpenseId),
				ready.admin.from("expense_currency_drafts").select("id").eq("id", draftId),
			]);
			expect(expenses.error).toBeNull();
			expect(expenses.data).toEqual([{ id: firstExpenseId }]);
			expect(ledgers.error).toBeNull();
			expect(ledgers.data).toEqual([{ expense_id: firstExpenseId }]);
			expect(drafts.error).toBeNull();
			expect(drafts.data).toEqual([]);
		} finally {
			await Promise.allSettled([
				blocker.close(),
				first.close(),
				second.close(),
			]);
			await observer.close();
		}
	}, 30_000);
});
