import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import {
	requireSeed,
	seedDepositRequest,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import {
	PrivacyFixture,
	type ReadyPrivacyFixture,
} from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";

const attackValues = ["allowed", "true", "1", "ALLOWed"];
const mutationResultSchema = z.object({
	mutationSucceeded: z.boolean(),
	value: z.string(),
});

function parseMutationResult(output: string) {
	const line = output.split("\n").at(-1);
	return mutationResultSchema.parse(JSON.parse(line ?? ""));
}

function authenticatedSession(userId: string): string {
	return `
set local role authenticated;
select set_config('request.jwt.claim.sub', '${userId}', true);
select set_config('request.jwt.claim.role', 'authenticated', true);`;
}

function visibilityAttack(
	ready: ReadyPrivacyFixture,
	expenseId: string,
	settingValue: string,
) {
	return runLocalSql(`
begin;
create function pg_temp.try_visibility_attack()
returns jsonb language plpgsql as $probe$
declare current_value text;
begin
  update public.expenses set visibility = 'trip' where id = '${expenseId}';
  select visibility into current_value from public.expenses where id = '${expenseId}';
  return jsonb_build_object('mutationSucceeded', true, 'value', current_value);
exception when others then
  select visibility into current_value from public.expenses where id = '${expenseId}';
  return jsonb_build_object('mutationSucceeded', false, 'value', current_value);
end;
$probe$;
${authenticatedSession(ready.aId)}
select set_config('app.expense_visibility_transition', '${settingValue}', true);
select pg_temp.try_visibility_attack();
rollback;
`);
}

function depositAttack(
	ready: ReadyPrivacyFixture,
	expenseId: string,
	settingValue: string,
) {
	return runLocalSql(`
begin;
create function pg_temp.try_deposit_attack()
returns jsonb language plpgsql as $probe$
declare current_value text;
begin
  update public.expenses
  set memo = jsonb_set(memo::jsonb, '{requestStatus}', '"sent"', true)::text
  where id = '${expenseId}';
  select memo::jsonb ->> 'requestStatus' into current_value
  from public.expenses where id = '${expenseId}';
  return jsonb_build_object('mutationSucceeded', true, 'value', current_value);
exception when others then
  select memo::jsonb ->> 'requestStatus' into current_value
  from public.expenses where id = '${expenseId}';
  return jsonb_build_object('mutationSucceeded', false, 'value', current_value);
end;
$probe$;
${authenticatedSession(ready.bId)}
select set_config('app.deposit_status_transition', '${settingValue}', true);
select pg_temp.try_deposit_attack();
rollback;
`);
}

describe("Todo 7 authenticated custom session-state attacks", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it.each(
		attackValues,
	)("cannot authorize a direct visibility transition with app.*=%s", async (settingValue) => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const result = visibilityAttack(ready, expenseId, settingValue);

		// Then
		expect(result.succeeded).toBeTrue();
		expect(parseMutationResult(result.output)).toEqual({
			mutationSucceeded: false,
			value: "private",
		});
	});

	it.each(
		attackValues,
	)("cannot authorize a direct deposit transition with app.*=%s", async (settingValue) => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));

		// When
		const result = depositAttack(ready, expenseId, settingValue);

		// Then
		expect(result.succeeded).toBeTrue();
		expect(parseMutationResult(result.output)).toEqual({
			mutationSucceeded: false,
			value: "pending",
		});
	});

	it("keeps the authorized visibility RPC available", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));

		// When
		const mutation = await ready.a.rpc("set_expense_visibility", {
			p_expense_id: expenseId,
			p_visibility: "trip",
		});

		// Then
		expect(mutation.error).toBeNull();
	});

	it("keeps the authorized deposit status RPC available", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));

		// When
		const mutation = await ready.a.rpc("update_deposit_request_status", {
			p_expense_id: expenseId,
			p_status: "sent",
		});

		// Then
		expect(mutation.error).toBeNull();
	});
});
