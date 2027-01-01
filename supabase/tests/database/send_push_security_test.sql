begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('48000000-0000-4000-8000-000000000001', 'push-owner@example.invalid', '{"name":"Owner"}'),
  ('48000000-0000-4000-8000-000000000002', 'push-editor@example.invalid', '{"name":"Editor"}'),
  ('48000000-0000-4000-8000-000000000003', 'push-viewer@example.invalid', '{"name":"Viewer"}'),
  ('48000000-0000-4000-8000-000000000004', 'push-outsider@example.invalid', '{"name":"Outsider"}');

insert into public.trips (id, title, start_date, end_date, created_by)
values (
  '48000000-0000-4000-8000-000000000101',
  'push security fixture',
  date '2026-01-01',
  date '2026-01-02',
  '48000000-0000-4000-8000-000000000001'
);

insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('48000000-0000-4000-8000-000000000101', '48000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('48000000-0000-4000-8000-000000000101', '48000000-0000-4000-8000-000000000002', 'editor', 'accepted', now()),
  ('48000000-0000-4000-8000-000000000101', '48000000-0000-4000-8000-000000000003', 'viewer', 'accepted', now());

create or replace function pg_temp.direct_notification_insert_allowed()
returns boolean
language plpgsql
security invoker
as $$
begin
  insert into public.notifications (
    trip_id, user_id, type, title, body, url, dedupe_key
  ) values (
    '48000000-0000-4000-8000-000000000101',
    '48000000-0000-4000-8000-000000000001',
    'forged', 'forged', 'forged', 'https://attacker.example', 'forged'
  );
  return true;
exception when insufficient_privilege then
  return false;
end;
$$;

create or replace function pg_temp.forged_request_allowed()
returns boolean
language plpgsql
security invoker
as $$
begin
  insert into public.expenses (
    trip_id, title, total_amount, currency, fx_rate, paid_by, split_type,
    expense_date, created_by, usage_type, memo
  ) values (
    '48000000-0000-4000-8000-000000000101', 'forged', 1200, 'KRW', 1,
    '48000000-0000-4000-8000-000000000001', 'equal', date '2026-01-01',
    '48000000-0000-4000-8000-000000000003', 'shared',
    '{"isDeposit":true,"isRequest":true}'
  );
  return true;
exception when insufficient_privilege then
  return false;
end;
$$;

select plan(6);

select ok(
  not exists (
    select 1 from pg_catalog.pg_policies
    where schemaname = 'public'
      and tablename = 'notifications'
      and cmd in ('INSERT', 'ALL')
  ),
  'notifications has no direct insert policy'
);
select ok(
  has_function_privilege('service_role', 'public.claim_trip_pushes(uuid,uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.claim_trip_pushes(uuid,uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.claim_trip_pushes(uuid,uuid)', 'EXECUTE'),
  'only send-push takes what goes to the phones'
);
select ok(
  not has_table_privilege('anon', 'public.notification_settings', 'SELECT')
    and not has_table_privilege('authenticated', 'public.notification_settings', 'DELETE'),
  'the settings table is closed to signed-out callers'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000002', true);
select is(
  pg_temp.direct_notification_insert_allowed(),
  false,
  'authenticated trip editor cannot directly forge a notification'
);
select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000003', true);
select is(
  pg_temp.forged_request_allowed(),
  false,
  'viewer cannot forge a deposit request'
);
reset role;
select is(
  (
    select count(*) from public.notifications
    where trip_id = '48000000-0000-4000-8000-000000000101' and type = 'deposit_request'
  ),
  0::bigint,
  'a refused request tells nobody'
);

select * from finish();
rollback;
