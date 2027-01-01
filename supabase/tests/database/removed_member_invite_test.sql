begin;

insert into auth.users (id, email) values
  ('63000000-0000-4000-8000-000000000001', 'removed-owner@example.invalid'),
  ('63000000-0000-4000-8000-000000000002', 'removed-member@example.invalid'),
  ('63000000-0000-4000-8000-000000000003', 'removed-leaver@example.invalid'),
  ('63000000-0000-4000-8000-000000000004', 'removed-friend@example.invalid');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('63000000-0000-4000-8000-000000000101', 'removal fixture', date '2026-01-01', date '2026-01-04', 'KRW', '63000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('63000000-0000-4000-8000-000000000101', '63000000-0000-4000-8000-000000000001', 'owner', 'accepted', now());
insert into public.trip_invites (trip_id, token, role, created_by, created_at) values
  ('63000000-0000-4000-8000-000000000101', 'removed-old', 'editor', '63000000-0000-4000-8000-000000000001', now() - interval '1 hour');

create or replace function pg_temp.act_as(p_user text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', p_user, true);
$$;

select plan(13);

set local role authenticated;
select pg_temp.act_as('63000000-0000-4000-8000-000000000002');
select is(public.accept_trip_invite('removed-old'), '63000000-0000-4000-8000-000000000101'::uuid, 'a member joins through the link');
select pg_temp.act_as('63000000-0000-4000-8000-000000000003');
select is(public.accept_trip_invite('removed-old'), '63000000-0000-4000-8000-000000000101'::uuid, 'another member joins through the same link');

select pg_temp.act_as('63000000-0000-4000-8000-000000000001');
select results_eq($$delete from public.trip_members where user_id = '63000000-0000-4000-8000-000000000002' returning user_id$$,
  array['63000000-0000-4000-8000-000000000002'::uuid], 'the owner removes the first member');
-- Made in the transaction of the removal, yet after it.
select set_config('test.newer', public.create_trip_invite('63000000-0000-4000-8000-000000000101', 'viewer'), true);

select pg_temp.act_as('63000000-0000-4000-8000-000000000002');
select throws_ok($$select public.accept_trip_invite('removed-old')$$, 'P0001', 'invite_unavailable', 'a removed person cannot return through the old link');
select throws_ok($$select public.preview_trip_invite('removed-old')$$, 'P0001', 'invite_unavailable', 'a removed person cannot preview through the old link');
select is((select count(*) from public.trips), 0::bigint, 'a removed person sees no trip');
select is(public.preview_trip_invite(current_setting('test.newer')) ->> 'is_member', 'false', 'a removed person can preview a newer invite');
select is(public.accept_trip_invite(current_setting('test.newer')), '63000000-0000-4000-8000-000000000101'::uuid, 'a removed person returns through a newer invite');
select is(public.preview_trip_invite('removed-old') ->> 'is_member', 'true', 'once back, the old link opens the trip again');

select pg_temp.act_as('63000000-0000-4000-8000-000000000003');
select results_eq($$delete from public.trip_members where user_id = '63000000-0000-4000-8000-000000000003' returning user_id$$,
  array['63000000-0000-4000-8000-000000000003'::uuid], 'the other member leaves alone');
select is(public.accept_trip_invite('removed-old'), '63000000-0000-4000-8000-000000000101'::uuid, 'who left alone may return through the old link');
select pg_temp.act_as('63000000-0000-4000-8000-000000000004');
select is(public.accept_trip_invite('removed-old'), '63000000-0000-4000-8000-000000000101'::uuid, 'the old link still works for everybody else');

select pg_temp.act_as('63000000-0000-4000-8000-000000000001');
select lives_ok($$delete from public.trips where id = '63000000-0000-4000-8000-000000000101'$$, 'a trip with a removal can be deleted');

select * from finish();
rollback;
