import type { SupabaseClient } from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import type { ReadyPrivacyFixture } from "./expense_privacy_fixture";

export type AtomicExpenseInput = {
	readonly scheduleId: string | null;
	readonly title: string;
	readonly totalAmount: number;
	readonly currency: string;
	readonly fxRate: number;
	readonly paidBy: string;
	readonly expenseDate: string;
	readonly memo: string;
	readonly usageType: string;
	readonly participants: unknown;
};

export type AtomicExpenseRequest = AtomicExpenseInput & {
	readonly tripId: string;
};

export class AtomicCreateTestError extends Error {
	override readonly name = "AtomicCreateTestError";

	constructor(readonly stage: "rpc_result") {
		super(`Todo 11 atomic create test failed at ${stage}`);
	}
}

export function atomicExpenseRequest(
	fixture: ReadyPrivacyFixture,
	input: AtomicExpenseInput,
): AtomicExpenseRequest {
	return { tripId: fixture.tripId, ...input };
}

export function atomicExpensePayload(
	request: AtomicExpenseRequest,
): Record<string, unknown> {
	return {
		p_trip_id: request.tripId,
		p_schedule_id: request.scheduleId,
		p_title: request.title,
		p_total_amount: request.totalAmount,
		p_currency: request.currency,
		p_fx_rate: request.fxRate,
		p_paid_by: request.paidBy,
		p_expense_date: request.expenseDate,
		p_memo: request.memo,
		p_usage_type: request.usageType,
		p_participants: request.participants,
	};
}

export async function createAtomicExpense(
	client: SupabaseClient,
	request: AtomicExpenseRequest,
) {
	return client.rpc(
		"create_expense_with_participants",
		atomicExpensePayload(request),
	);
}

export function requireAtomicExpenseId(value: unknown): string {
	if (typeof value !== "string") {
		throw new AtomicCreateTestError("rpc_result");
	}
	return value;
}
