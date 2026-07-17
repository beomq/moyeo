import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import {
	PrivacyFixture,
	type ReadyPrivacyFixture,
} from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";

const probeResultSchema = z.object({
	mutationSucceeded: z.boolean(),
	receiptExpenseId: z.string().uuid().nullable(),
});

const residueSchema = z
	.object({
		functionExists: z.boolean(),
		triggerExists: z.boolean(),
	})
	.strict();

function privateExpenseValues(
	ready: ReadyPrivacyFixture,
	expenseId: string,
	receiptId: string,
): string {
	return `(
    '${expenseId}', '${ready.tripId}', 'nested trigger probe', 1, 'KRW', 1,
    '${ready.aId}', 'equal', date '2026-01-01', '${ready.aId}', 'individual',
    'private', '${receiptId}',
    '{"payerType":"personal","usageType":"private","paymentType":"private","isDeposit":false,"isRequest":false}'
  )`;
}

function runNestedTriggerProbe(
	ready: ReadyPrivacyFixture,
	expenseId: string,
	receiptId: string,
	probeSuffix: string,
) {
	const functionName = `todo7_nested_link_${probeSuffix}`;
	const triggerName = `todo7_nested_link_${probeSuffix}`;
	const result = runLocalSql(`
begin;
alter table public.expenses disable trigger expense_draft_receipt_link;
insert into public.expenses (
  id, trip_id, title, total_amount, currency, fx_rate, paid_by, split_type,
  expense_date, created_by, usage_type, visibility, receipt_id, memo
) values ${privateExpenseValues(ready, expenseId, receiptId)};
alter table public.expenses enable trigger expense_draft_receipt_link;

create function public.${functionName}()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public as $trigger$
begin
  update public.receipts set expense_id = new.id where id = '${receiptId}';
  return new;
end;
$trigger$;
create trigger ${triggerName}
after update of title on public.expenses
for each row when (new.id = '${expenseId}')
execute function public.${functionName}();

create function pg_temp.try_nested_link()
returns jsonb language plpgsql as $probe$
declare linked_expense uuid;
begin
  update public.expenses set title = 'authenticated nested trigger attack'
  where id = '${expenseId}';
  select expense_id into linked_expense from public.receipts where id = '${receiptId}';
  return jsonb_build_object(
    'mutationSucceeded', true, 'receiptExpenseId', linked_expense
  );
exception when others then
  select expense_id into linked_expense from public.receipts where id = '${receiptId}';
  return jsonb_build_object(
    'mutationSucceeded', false, 'receiptExpenseId', linked_expense
  );
end;
$probe$;

set local role authenticated;
select set_config('request.jwt.claim.sub', '${ready.aId}', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select pg_temp.try_nested_link();
rollback;
`);
	return { result, functionName, triggerName };
}

describe("Todo 7 nested-trigger authorization spoof", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("does not trust an arbitrary admin trigger depth to link a receipt", async () => {
		// Given
		const ready = fixture.ready();
		const receiptId = crypto.randomUUID();
		const expenseId = crypto.randomUUID();
		const probeSuffix = crypto.randomUUID().replaceAll("-", "");
		const draftWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			image_url: `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`,
			created_by: ready.aId,
		});
		expect(draftWrite.error).toBeNull();

		// When
		const probe = runNestedTriggerProbe(
			ready,
			expenseId,
			receiptId,
			probeSuffix,
		);
		const outputLine = probe.result.output.split("\n").at(-1);
		const residue = runLocalSql(`
select jsonb_build_object(
  'functionExists', to_regprocedure('public.${probe.functionName}()') is not null,
  'triggerExists', exists (
    select 1 from pg_catalog.pg_trigger
    where tgname = '${probe.triggerName}' and not tgisinternal
  )
);`);

		// Then
		expect(probe.result.succeeded).toBeTrue();
		expect(probeResultSchema.parse(JSON.parse(outputLine ?? ""))).toEqual({
			mutationSucceeded: false,
			receiptExpenseId: null,
		});
		expect(residue.succeeded).toBeTrue();
		expect(residueSchema.parse(JSON.parse(residue.output))).toEqual({
			functionExists: false,
			triggerExists: false,
		});
	});
});
