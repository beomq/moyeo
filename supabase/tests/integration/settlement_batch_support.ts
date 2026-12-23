import { expect } from "bun:test";
import { z } from "zod";
import { type GlobalTripActor, type ReadyGlobalTripFixture, runLocalSql } from "./global_trip_test_support";

const minor = z.string().regex(/^(0|[1-9]\d*)$/);
const stamp = z.iso.datetime({ offset: true });
const status = z.enum(["open", "partial", "closed", "cancelling", "cancelled", "review"]);
const route = z.object({ from_user_id: z.uuid(), to_user_id: z.uuid(), amount_minor: minor });
const transfer = route.extend({
	transfer_id: z.uuid(), received_at: stamp.nullable(), received_by: z.uuid().nullable(),
	reversed_at: stamp.nullable(), reversed_by: z.uuid().nullable(),
	reversal_reason: z.enum(["returned", "mistaken"]).nullable(),
	can_confirm: z.boolean(), can_reverse: z.boolean(),
});
const scope = z.object({
	expense_ids: z.array(z.uuid()), expense_count: z.int(), share_count: z.int(), outstanding_minor: minor,
});
const batch = scope.extend({
	batch_id: z.uuid(), trip_id: z.uuid(), source_revision: minor, batch_version: minor, status,
	base_currency: z.string(), exponent: z.int(), opened_by: z.uuid().nullable(), opened_at: stamp,
	closed_at: stamp.nullable(), cancel_requested_by: z.uuid().nullable(), cancel_requested_at: stamp.nullable(),
	cancelled_at: stamp.nullable(), transfers: z.array(transfer), remaining_transfers: z.array(transfer),
	can_cancel: z.boolean(), review_reason: z.string().nullable(),
});
const balances = z.array(z.object({
	user_id: z.uuid(), net_minor: z.string().regex(/^-?\d+$/), paid_minor: minor, owed_minor: minor,
}));
const pending = scope.extend({ balances });
const snapshot = z.object({
	revision: minor, viewer_revision: minor, complete: z.boolean(), reasons: z.array(z.string()),
	confirmed_total_minor: minor, shared_total_minor: minor, balances, pending,
	active_batch: batch.nullable(), batch_history: z.array(batch),
});
const preview = pending.extend({
	trip_id: z.uuid(), revision: minor, base_currency: z.string(), exponent: z.int(),
	transfers: z.array(route), zero_net: z.boolean(), can_open: z.boolean(),
});
export const result = z.object({
	trip_id: z.uuid(), batch_id: z.uuid(), batch_version: minor, status, changed: z.boolean(),
	revision: minor, viewer_revision: minor, request_id: z.uuid(), transfer_id: z.uuid().nullable(),
	affected_ids: z.array(z.uuid()).min(1),
});
export type Batch = z.infer<typeof batch>;
export type State = Pick<Batch, "batch_id" | "batch_version">;

export function sql(query: string) {
	const value = runLocalSql(query);
	expect(value.succeeded).toBeTrue();
	return value.output;
}

export async function success(actor: GlobalTripActor, name: string, args: Record<string, unknown>): Promise<unknown> {
	const reply = await actor.client.rpc(name, args);
	expect(reply.error).toBeNull();
	return reply.data;
}

type Expense = {
	readonly payer: GlobalTripActor;
	readonly shares: readonly (readonly [GlobalTripActor, number | string])[];
	readonly author?: GlobalTripActor;
	readonly memo?: string;
	readonly usage?: string;
};

export async function expense(f: ReadyGlobalTripFixture, input: Expense) {
	const amount = input.shares.reduce((n, [, share]) => n + BigInt(share), 0n).toString();
	return z.uuid().parse(await success(input.author ?? f.owner, "create_expense_v2", {
		p_trip_id: f.trip.id, p_schedule_id: null, p_place_id: null, p_title: "shared",
		p_original_amount_minor: amount, p_original_currency: "KRW", p_base_amount_minor: amount,
		p_fx_to_base: "1", p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null,
		p_rate_date: null, p_fetched_at: null, p_paid_by: input.payer.id, p_expense_date: "2026-09-01",
		p_memo: input.memo ?? "{}", p_usage_type: input.usage ?? "shared",
		p_participant_ids: input.shares.map(([actor]) => actor.id),
		p_participant_amounts_minor: input.shares.map(([, share]) => String(share)),
		p_idempotency_key: crypto.randomUUID(),
	}));
}

export async function readBook(f: ReadyGlobalTripFixture, actor = f.owner) {
	return snapshot.parse(await success(actor, "trip_settlement_snapshot", { p_trip_id: f.trip.id }));
}

export async function readPreview(f: ReadyGlobalTripFixture, actor = f.owner) {
	return preview.parse(await success(actor, "preview_trip_settlement", { p_trip_id: f.trip.id }));
}

export function openArgs(f: ReadyGlobalTripFixture, revision: string) {
	return { p_trip_id: f.trip.id, p_expected_revision: revision, p_request_id: crypto.randomUUID() };
}

export async function openBatch(f: ReadyGlobalTripFixture) {
	const before = await readPreview(f);
	const args = openArgs(f, before.revision);
	const opened = result.parse(await success(f.owner, "open_settlement_batch", args));
	const current = (await readBook(f)).active_batch;
	if (!current) throw new TypeError("missing_active_batch");
	expect(opened).toMatchObject({
		trip_id: f.trip.id, request_id: args.p_request_id, batch_id: current.batch_id, status: "open",
		batch_version: "1", changed: true, affected_ids: before.expense_ids, transfer_id: null,
	});
	expect(current.source_revision).toBe(before.revision);
	expect(current.transfers.map((x) => route.parse(x))).toEqual(before.transfers);
	return current;
}

export function confirmArgs(b: State, transferId: string) {
	return { p_transfer_id: transferId, p_expected_batch_version: b.batch_version, p_request_id: crypto.randomUUID() };
}

export function cancelArgs(b: State) {
	return { p_batch_id: b.batch_id, p_expected_batch_version: b.batch_version, p_request_id: crypto.randomUUID() };
}
