begin;

insert into auth.users (id, email) values
  ('64000000-0000-4000-8000-000000000001', 'left-owner@example.invalid'),
  ('64000000-0000-4000-8000-000000000002', 'left-member@example.invalid'),
  ('64000000-0000-4000-8000-000000000003', 'left-other-owner@example.invalid');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('64000000-0000-4000-8000-000000000101', 'left behind fixture', date '2026-01-01', date '2026-01-04', 'KRW', '64000000-0000-4000-8000-000000000001'),
  ('64000000-0000-4000-8000-000000000102', 'foreign fixture', date '2026-01-01', date '2026-01-04', 'KRW', '64000000-0000-4000-8000-000000000003');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('64000000-0000-4000-8000-000000000101', '64000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('64000000-0000-4000-8000-000000000101', '64000000-0000-4000-8000-000000000002', 'viewer', 'accepted', now()),
  ('64000000-0000-4000-8000-000000000102', '64000000-0000-4000-8000-000000000003', 'owner', 'accepted', now());
insert into public.places (id, trip_id, name, lat, lng, created_by) values
  ('64000000-0000-4000-8000-000000000201', '64000000-0000-4000-8000-000000000101', 'rated', 37, 127, '64000000-0000-4000-8000-000000000001'),
  ('64000000-0000-4000-8000-000000000202', '64000000-0000-4000-8000-000000000102', 'foreign', 37, 127, '64000000-0000-4000-8000-000000000003');
insert into public.shopping_items (trip_id, name, created_by) values
  ('64000000-0000-4000-8000-000000000101', 'member item', '64000000-0000-4000-8000-000000000002'),
  ('64000000-0000-4000-8000-000000000101', 'member item 2', '64000000-0000-4000-8000-000000000002');

-- Without a WHERE or RETURNING column only the policy of the command itself
-- applies, so the statements below carry neither.
create function pg_temp.reached(p_statement text) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute p_statement;
  get diagnostics n = row_count;
  return n;
end;
$$;

select plan(11);

set local role authenticated;
select set_config('request.jwt.claim.sub', '64000000-0000-4000-8000-000000000002', true);
select lives_ok($$insert into public.place_ratings (place_id, user_id, rating)
  values ('64000000-0000-4000-8000-000000000201', '64000000-0000-4000-8000-000000000002', 3)
  on conflict (place_id, user_id) do update set rating = excluded.rating$$, 'a member rates a place');
select lives_ok($$insert into public.place_ratings (place_id, user_id, rating)
  values ('64000000-0000-4000-8000-000000000201', '64000000-0000-4000-8000-000000000002', 5)
  on conflict (place_id, user_id) do update set rating = excluded.rating$$, 'a member changes the rating');
select is((select rating from public.place_ratings), 5, 'the changed rating is stored');
select throws_ok($$update public.place_ratings set place_id = '64000000-0000-4000-8000-000000000202'$$,
  '42501', null, 'a member cannot move a rating into a foreign trip');
select is(pg_temp.reached($$delete from public.shopping_items where name = 'member item 2'$$), 1::bigint, 'a member deletes an item of their own');

reset role;
delete from public.trip_members where user_id = '64000000-0000-4000-8000-000000000002';
set local role authenticated;
select is(pg_temp.reached('update public.place_ratings set rating = 1'), 0::bigint, 'who is gone cannot change the rating left behind');
select is(pg_temp.reached($$update public.place_ratings set place_id = '64000000-0000-4000-8000-000000000202'$$), 0::bigint, 'who is gone cannot move the rating into a foreign trip');
select is(pg_temp.reached('delete from public.place_ratings'), 0::bigint, 'who is gone cannot delete the rating left behind');
select is(pg_temp.reached('delete from public.shopping_items'), 0::bigint, 'who is gone cannot delete items of the shared list');

select set_config('request.jwt.claim.sub', '64000000-0000-4000-8000-000000000001', true);
select is((select rating from public.place_ratings), 5, 'the trip still sees the rating as it was');
select is(pg_temp.reached('delete from public.shopping_items'), 1::bigint, 'the owner still deletes any item of the trip');

select * from finish();
rollback;
