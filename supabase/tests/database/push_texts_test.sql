begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('65000000-0000-4000-8000-000000000001', 'texts-owner@example.invalid', '{"name":"Owner"}'),
  ('65000000-0000-4000-8000-000000000002', 'texts-member@example.invalid', '{"name":"Member"}');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('65000000-0000-4000-8000-000000000101', 'texts fixture', date '2026-01-01', date '2026-01-02', 'KRW', '65000000-0000-4000-8000-000000000001'),
  ('65000000-0000-4000-8000-000000000102', 'dollar fixture', date '2026-01-01', date '2026-01-02', 'USD', '65000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('65000000-0000-4000-8000-000000000101', '65000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('65000000-0000-4000-8000-000000000101', '65000000-0000-4000-8000-000000000002', 'editor', 'accepted', now()),
  ('65000000-0000-4000-8000-000000000102', '65000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('65000000-0000-4000-8000-000000000102', '65000000-0000-4000-8000-000000000002', 'editor', 'accepted', now());
select set_config('request.jwt.claim.sub', '65000000-0000-4000-8000-000000000001', true);
insert into public.expenses (id, trip_id, title, total_amount, currency, fx_rate, paid_by, expense_date, created_by, usage_type, memo) values
  ('65000000-0000-4000-8000-000000000201', '65000000-0000-4000-8000-000000000101', 'asked', 1234567, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('65000000-0000-4000-8000-000000000202', '65000000-0000-4000-8000-000000000101', 'asked', 0, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('65000000-0000-4000-8000-000000000203', '65000000-0000-4000-8000-000000000101', 'asked', 24.50, 'USD', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('65000000-0000-4000-8000-000000000204', '65000000-0000-4000-8000-000000000101', 'asked', 1200, 'JPY', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('65000000-0000-4000-8000-000000000205', '65000000-0000-4000-8000-000000000101', 'asked', 1000.50, 'THB', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('65000000-0000-4000-8000-000000000206', '65000000-0000-4000-8000-000000000101', 'asked', 99999999999999999999, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('65000000-0000-4000-8000-000000000209', '65000000-0000-4000-8000-000000000102', repeat('가', 150), 1, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}');

-- The sum closes each text, so no particle has to follow a currency name.
create function pg_temp.sum_in(p_type text, p_event text)
returns text language sql as $$
  select substring(notice.body from '(?:· |: )([^·:]+)$')
  from public.notifications notice
  where notice.type = p_type and notice.source_id = ('65000000-0000-4000-8000-000000000' || p_event)::uuid;
$$;

-- The sender counts UTF-16 units: an emoji is two.
create function pg_temp.units_in(p_type text) returns integer language sql as $$
  select char_length(notice.body) + char_length(regexp_replace(notice.body, '[\u0001-\uFFFF]', '', 'g'))
  from public.notifications notice
  where notice.type = p_type and notice.trip_id = '65000000-0000-4000-8000-000000000103';
$$;

select plan(11);

select ok(not coalesce(has_function_privilege('authenticated', to_regprocedure('private.money_text(numeric, text)'), 'EXECUTE'), true)
  and not coalesce(has_function_privilege('anon', to_regprocedure('private.money_text(numeric, text)'), 'EXECUTE'), true), 'clients cannot call the formatter');

select is(pg_temp.sum_in('deposit_request', '201'), '1,234,567원', 'won are grouped by thousands');
select is(pg_temp.sum_in('deposit_request', '202'), '0원', 'nothing is written as zero');
select is(pg_temp.sum_in('deposit_request', '203'), '24.50달러', 'dollars stay dollars with their cents');
select is(pg_temp.sum_in('deposit_request', '204'), '1,200엔', 'yen have no decimals');
select is(pg_temp.sum_in('deposit_request', '205'), 'THB 1,000.50', 'a currency without a name keeps its code');
select is(pg_temp.sum_in('deposit_request', '206'), '99,999,999,999,999,999,999원', 'the largest sum the column holds is written whole');

select is((select body from public.notifications where source_id = '65000000-0000-4000-8000-000000000209'),
  'Owner님이 회비를 보내 달라고 했어요: "' || repeat('가', 150) || '" · 1원', 'a title of 150 characters is written whole');
update public.profiles set name = repeat('😀', 300) where id = '65000000-0000-4000-8000-000000000001';
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('65000000-0000-4000-8000-000000000103', 'long fixture', date '2026-01-01', date '2026-01-02', 'THB', '65000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('65000000-0000-4000-8000-000000000103', '65000000-0000-4000-8000-000000000002', 'editor', 'accepted', now()),
  ('65000000-0000-4000-8000-000000000103', '65000000-0000-4000-8000-000000000001', 'owner', 'accepted', now());
insert into public.expenses (id, trip_id, title, total_amount, currency, fx_rate, paid_by, expense_date, created_by, usage_type, memo) values
  ('65000000-0000-4000-8000-000000000210', '65000000-0000-4000-8000-000000000103', repeat('🎉', 600), 12345678901234567890.55, 'THB', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}');
select cmp_ok(pg_temp.units_in('deposit_request'), '<=', 500, 'a deposit request of any length is one the sender takes');
select cmp_ok(pg_temp.units_in('member_join'), '<=', 500, 'so is a join');
select is(pg_temp.sum_in('deposit_request', '210'), 'THB 12,345,678,901,234,567,890.55', 'the sum of a shortened text stays whole');

select * from finish();
rollback;
