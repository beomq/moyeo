import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	atomicExpenseRequest,
	createAtomicExpense,
} from "./expense_atomic_create_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";

const failureAmount = 9876543.21;

describe("Todo 11 atomic public expense rollback", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("rolls back the parent when an otherwise valid participant insert fails", async () => {
		// Given
		const ready = fixture.ready();
		const title = `todo11-atomic-${crypto.randomUUID()}`;
		const installation = runLocalSql(`
			create or replace function public.todo11_force_atomic_participant_failure()
			returns trigger language plpgsql as $$
			begin
				if new.amount = ${failureAmount}::numeric then
					raise exception 'todo11_atomic_participant_failure';
				end if;
				return new;
			end;
			$$;
			drop trigger if exists todo11_force_atomic_participant_failure
				on public.expense_participants;
			create trigger todo11_force_atomic_participant_failure
			before insert on public.expense_participants
			for each row execute function public.todo11_force_atomic_participant_failure();
		`);
		expect(installation.succeeded).toBeTrue();
		const request = atomicExpenseRequest(ready, {
			scheduleId: null,
			title,
			totalAmount: failureAmount,
			currency: "KRW",
			fxRate: 1,
			paidBy: ready.aId,
			expenseDate: "2026-07-16",
			memo: "{}",
			usageType: "individual",
			participants: [
				{ user_id: ready.aId, amount: failureAmount, is_settled: false },
			],
		});

		try {
			// When
			const mutation = await createAtomicExpense(ready.a, request);

			// Then
			expect(mutation.error).not.toBeNull();
			const residue = runLocalSql(`
				select count(expense.id)::text || ':' || count(participant.id)::text
				from public.expenses expense
				left join public.expense_participants participant
					on participant.expense_id = expense.id
				where expense.title = '${title}';
			`);
			expect(residue.succeeded).toBeTrue();
			expect(residue.output).toBe("0:0");
		} finally {
			const cleanup = runLocalSql(`
				drop trigger if exists todo11_force_atomic_participant_failure
					on public.expense_participants;
				drop function if exists public.todo11_force_atomic_participant_failure();
			`);
			expect(cleanup.succeeded).toBeTrue();
		}
	});
});
