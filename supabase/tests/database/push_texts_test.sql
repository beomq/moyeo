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
insert into public.expenses (id, trip_id, title, total_amount, currency, fx_rate, paid_by, expense_date, created_by, usage_type) values
  ('65000000-0000-4000-8000-000000000201', '65000000-0000-4000-8000-000000000101', 'asked', 1234567, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000202', '65000000-0000-4000-8000-000000000101', 'asked', 0, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000203', '65000000-0000-4000-8000-000000000101', 'asked', 24.50, 'USD', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000204', '65000000-0000-4000-8000-000000000101', 'asked', 1200, 'JPY', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000205', '65000000-0000-4000-8000-000000000101', 'asked', 1000.50, 'THB', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000206', '65000000-0000-4000-8000-000000000101', 'asked', 99999999999999999999, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000207', '65000000-0000-4000-8000-000000000101', 'asked', 49000, 'KRW', 1, '65000000-0000-4000-8000-000000000001', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000208', '65000000-0000-4000-8000-000000000102', 'asked', 24.50, 'USD', 1, '65000000-0000-4000-8000-000000000001', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000209', '65000000-0000-4000-8000-000000000102', repeat('가', 150), 1, 'KRW', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared'),
  ('65000000-0000-4000-8000-000000000210', '65000000-0000-4000-8000-000000000102', repeat('🎉', 600), 12345678901234567890.55, 'THB', 1, '65000000-0000-4000-8000-000000000002', date '2026-01-01', '65000000-0000-4000-8000-000000000001', 'shared');
insert into public.expense_participants (expense_id, user_id, amount, is_settled) values
  ('65000000-0000-4000-8000-000000000207', '65000000-0000-4000-8000-000000000002', 24500, false),
  ('65000000-0000-4000-8000-000000000208', '65000000-0000-4000-8000-000000000002', 12.25, false);

-- The sum closes each text, so no particle has to follow a currency name.
create function pg_temp.sum_in(p_type text, p_entity uuid, p_trip uuid default '65000000-0000-4000-8000-000000000101')
returns text language sql as $$
  select substring(event.body from '(?:· |: )([^·:]+)$')
  from public.claim_push_event(p_trip, p_type, p_entity, 'texts-' || right(p_entity::text, 3)) event;
$$;

-- The sender counts UTF-16 units: an emoji is two.
create function pg_temp.units_in(p_type text, p_entity uuid) returns integer language sql as $$
  select char_length(event.body) + char_length(regexp_replace(event.body, '[\u0001-\uFFFF]', '', 'g'))
  from public.claim_push_event('65000000-0000-4000-8000-000000000102', p_type, p_entity, 'texts-long') event;
$$;

select plan(15);

select ok(not coalesce(has_function_privilege('authenticated', to_regprocedure('private.money_text(numeric, text)'), 'EXECUTE'), true)
  and not coalesce(has_function_privilege('anon', to_regprocedure('private.money_text(numeric, text)'), 'EXECUTE'), true), 'clients cannot call the formatter');

set local role authenticated;
select set_config('request.jwt.claim.sub', '65000000-0000-4000-8000-000000000001', true);
select is(pg_temp.sum_in('deposit_request', '65000000-0000-4000-8000-000000000201'), '1,234,567원', 'won are grouped by thousands');
select is(pg_temp.sum_in('deposit_request', '65000000-0000-4000-8000-000000000202'), '0원', 'nothing is written as zero');
select is(pg_temp.sum_in('deposit_request', '65000000-0000-4000-8000-000000000203'), '24.50달러', 'dollars stay dollars with their cents');
select is(pg_temp.sum_in('deposit_request', '65000000-0000-4000-8000-000000000204'), '1,200엔', 'yen have no decimals');
select is(pg_temp.sum_in('deposit_request', '65000000-0000-4000-8000-000000000205'), 'THB 1,000.50', 'a currency without a name keeps its code');
select is(pg_temp.sum_in('deposit_request', '65000000-0000-4000-8000-000000000206'), '99,999,999,999,999,999,999원', 'the largest sum the column holds is written whole');
select is(pg_temp.sum_in('settlement', '65000000-0000-4000-8000-000000000002'), '24,500원', 'a settlement request uses the currency of the trip');
select is(pg_temp.sum_in('settlement', '65000000-0000-4000-8000-000000000002', '65000000-0000-4000-8000-000000000102'), '12.25달러', 'a settlement request in a dollar trip is in dollars');
select is((select count(*) from public.claim_push_event('65000000-0000-4000-8000-000000000101', 'member_join', '65000000-0000-4000-8000-000000000001', 'texts-join')), 1::bigint, 'a join still reaches the other member');

select is((select event.body from public.claim_push_event('65000000-0000-4000-8000-000000000102', 'deposit_request', '65000000-0000-4000-8000-000000000209', 'texts-whole') event),
  'Owner님이 회비를 보내 달라고 했어요: "' || repeat('가', 150) || '" · 1원', 'a title of 150 characters is written whole');
reset role;
update public.profiles set name = repeat('😀', 300) where id = '65000000-0000-4000-8000-000000000001';
set local role authenticated;
select cmp_ok(pg_temp.units_in('deposit_request', '65000000-0000-4000-8000-000000000210'), '<=', 500, 'a deposit request of any length is one the sender takes');
select cmp_ok(pg_temp.units_in('settlement', '65000000-0000-4000-8000-000000000002'), '<=', 500, 'so is a settlement request');
select cmp_ok(pg_temp.units_in('member_join', '65000000-0000-4000-8000-000000000001'), '<=', 500, 'so is a join');
reset role;
select is((select substring(body from '(?:· )([^·:]+)$') from public.notifications where dedupe_key like 'deposit_request:%:texts-long'), 'THB 12,345,678,901,234,567,890.55', 'the sum of a shortened text stays whole');

select * from finish();
rollback;
