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

insert into public.expenses (
  id, trip_id, title, total_amount, currency, fx_rate, paid_by, split_type,
  expense_date, created_by, usage_type
) values (
  '48000000-0000-4000-8000-000000000201',
  '48000000-0000-4000-8000-000000000101',
  'server-owned request details',
  1200,
  'KRW',
  1,
  '48000000-0000-4000-8000-000000000003',
  'equal',
  date '2026-01-01',
  '48000000-0000-4000-8000-000000000002',
  'shared'
);

insert into public.expense_participants (
  expense_id, user_id, amount, is_settled
) values (
  '48000000-0000-4000-8000-000000000201',
  '48000000-0000-4000-8000-000000000002',
  600,
  false
);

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

create or replace function pg_temp.push_claim_allowed(
  p_trip_id uuid,
  p_event_type text,
  p_entity_id uuid,
  p_dedupe_key text
)
returns boolean
language plpgsql
security invoker
as $$
begin
  perform * from public.claim_push_event(
    p_trip_id, p_event_type, p_entity_id, p_dedupe_key
  );
  return true;
exception when insufficient_privilege then
  return false;
end;
$$;

select plan(14);

select ok(
  to_regprocedure('public.claim_push_event(uuid,text,uuid,text)') is not null,
  'authenticated push event claim RPC exists'
);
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
  has_function_privilege('authenticated', 'public.claim_push_event(uuid,text,uuid,text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.claim_push_event(uuid,text,uuid,text)', 'EXECUTE'),
  'only authenticated callers can execute the push claim RPC'
);
select ok(
  not has_table_privilege('authenticated', 'public.push_event_claims', 'SELECT')
    and not has_table_privilege('authenticated', 'public.push_event_claims', 'INSERT'),
  'authenticated callers have no direct rate-limit or dedupe table access'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000002', true);
select is(
  pg_temp.direct_notification_insert_allowed(),
  false,
  'authenticated trip editor cannot directly forge a notification'
);

select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000004', true);
select is(
  pg_temp.push_claim_allowed(
    '48000000-0000-4000-8000-000000000101',
    'member_join',
    '48000000-0000-4000-8000-000000000004',
    'outsider-claim'
  ),
  false,
  'outsider cannot claim a known trip event'
);

select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000002', true);
select is(
  (
    select array_agg(recipient_id order by recipient_id)
    from public.claim_push_event(
      '48000000-0000-4000-8000-000000000101',
      'member_join',
      '48000000-0000-4000-8000-000000000002',
      'editor-joined'
    )
  ),
  array[
    '48000000-0000-4000-8000-000000000001'::uuid,
    '48000000-0000-4000-8000-000000000003'::uuid
  ],
  'member event recipients are derived from accepted trip membership'
);
reset role;
select is(
  (
    select array_agg(distinct url)
    from public.notifications
    where dedupe_key like 'member_join:%:editor-joined'
  ),
  array['/trips/48000000-0000-4000-8000-000000000101'::text],
  'member event stores only its canonical internal URL'
);
set local role authenticated;
select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000002', true);
select is(
  (
    select count(*)
    from public.claim_push_event(
      '48000000-0000-4000-8000-000000000101',
      'member_join',
      '48000000-0000-4000-8000-000000000002',
      'editor-joined'
    )
  ),
  0::bigint,
  'duplicate event claim produces no second dispatch'
);

select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000003', true);
select is(
  pg_temp.push_claim_allowed(
    '48000000-0000-4000-8000-000000000101',
    'deposit_request',
    '48000000-0000-4000-8000-000000000201',
    'viewer-forgery'
  ),
  false,
  'viewer cannot forge a deposit request event'
);

select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000003', true);
select is(
  (
    select array_agg(recipient_id order by recipient_id)
    from public.claim_push_event(
      '48000000-0000-4000-8000-000000000101',
      'settlement',
      '48000000-0000-4000-8000-000000000002',
      'viewer-settlement'
    )
  ),
  array['48000000-0000-4000-8000-000000000002'::uuid],
  'settlement recipient is derived from the authenticated payer and debtor'
);

select set_config('request.jwt.claim.sub', '48000000-0000-4000-8000-000000000001', true);
select is(
  (
    select count(*)
    from generate_series(1, 10) sequence
    cross join lateral public.claim_push_event(
      '48000000-0000-4000-8000-000000000101',
      'member_join',
      '48000000-0000-4000-8000-000000000001',
      'rate-' || sequence::text
    )
  ),
  20::bigint,
  'first ten actor-trip events are dispatchable within the rate window'
);
select is(
  (
    select count(*)
    from public.claim_push_event(
      '48000000-0000-4000-8000-000000000101',
      'member_join',
      '48000000-0000-4000-8000-000000000001',
      'rate-11'
    )
  ),
  0::bigint,
  'eleventh actor-trip event is rate limited'
);

reset role;
select is(
  (
    select count(*) from public.notifications
    where dedupe_key like 'member_join:%:editor-joined'
  ),
  2::bigint,
  'dedupe keeps exactly one in-app notification per derived recipient'
);

select * from finish();
rollback;
