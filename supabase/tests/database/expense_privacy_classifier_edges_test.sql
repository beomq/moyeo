begin;

select plan(3);

create or replace function pg_temp.classify_expense(payload jsonb)
returns jsonb language plpgsql as $$
declare
  result jsonb;
begin
  execute 'select private.classify_expense_visibility($1)' into result using payload;
  return result;
end;
$$;

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000001',
    'usage_type', 'individual',
    'memo', '{"usageType":"private","paymentType":"private","payerType":"mystery"}',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )) ->> 'visibility',
  'trip',
  'classifier fails unknown payer types closed'
);

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000001',
    'usage_type', 'individual',
    'memo', '{"usageType":"private","paymentType":"private","isDeposit":{"bad":true}}',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )) ->> 'visibility',
  'trip',
  'classifier fails malformed marker types closed'
);

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000001',
    'usage_type', 'individual',
    'memo', '{"usageType":"common","paymentType":"private"}',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )) ->> 'visibility',
  'trip',
  'classifier rejects common usage markers'
);

select * from finish();
rollback;
