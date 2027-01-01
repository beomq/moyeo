begin;

insert into auth.users (id, email) values
  ('62000000-0000-4000-8000-000000000001', 'consent-owner@example.invalid'),
  ('62000000-0000-4000-8000-000000000002', 'consent-member@example.invalid'),
  ('62000000-0000-4000-8000-000000000003', 'consent-pending@example.invalid'),
  ('62000000-0000-4000-8000-000000000004', 'consent-stranger@example.invalid');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('62000000-0000-4000-8000-000000000101', 'consent fixture', date '2026-01-01', date '2026-01-04', 'KRW', '62000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('62000000-0000-4000-8000-000000000101', '62000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('62000000-0000-4000-8000-000000000101', '62000000-0000-4000-8000-000000000002', 'editor', 'accepted', now()),
  ('62000000-0000-4000-8000-000000000101', '62000000-0000-4000-8000-000000000003', 'viewer', 'pending', null);
insert into public.trip_invites (trip_id, token, role, created_by) values
  ('62000000-0000-4000-8000-000000000101', 'consent-live', 'viewer', '62000000-0000-4000-8000-000000000001');

select plan(9);

set local role authenticated;
select set_config('request.jwt.claim.sub', '62000000-0000-4000-8000-000000000001', true);
select throws_ok($$insert into public.trip_members (trip_id, user_id, role, status)
  values ('62000000-0000-4000-8000-000000000101', '62000000-0000-4000-8000-000000000004', 'viewer', 'accepted')$$,
  '42501', null, 'an owner cannot add somebody who never accepted');
select throws_ok($$update public.trip_members set status = 'accepted'
  where user_id = '62000000-0000-4000-8000-000000000003'$$,
  '42501', null, 'an owner cannot accept on behalf of a pending person');
select throws_ok($$update public.trip_members set user_id = '62000000-0000-4000-8000-000000000004'
  where user_id = '62000000-0000-4000-8000-000000000002'$$,
  '42501', null, 'an owner cannot put another person in the place of a member');
select is((select count(*) from public.list_trip_member_displays('62000000-0000-4000-8000-000000000101')
  where id = '62000000-0000-4000-8000-000000000004'), 0::bigint, 'the name of a stranger stays hidden');

select results_eq($$update public.trip_members set role = 'viewer'
  where trip_id = '62000000-0000-4000-8000-000000000101' and user_id = '62000000-0000-4000-8000-000000000002'
  returning role::text$$, array['viewer'], 'an owner still changes a role the way the app does');
select results_eq($$delete from public.trip_members
  where trip_id = '62000000-0000-4000-8000-000000000101' and user_id = '62000000-0000-4000-8000-000000000002'
  returning user_id$$, array['62000000-0000-4000-8000-000000000002'::uuid], 'an owner still removes a member');
select throws_ok($$insert into public.trip_members (trip_id, user_id, role, status)
  values ('62000000-0000-4000-8000-000000000101', '62000000-0000-4000-8000-000000000002', 'viewer', 'accepted')$$,
  '42501', null, 'an owner cannot bring back somebody who is gone');

select set_config('request.jwt.claim.sub', '62000000-0000-4000-8000-000000000004', true);
select is(public.accept_trip_invite('consent-live'), '62000000-0000-4000-8000-000000000101'::uuid, 'a person joins by accepting an invite');
select results_eq($$select role::text, status::text from public.trip_members
  where user_id = '62000000-0000-4000-8000-000000000004'$$, $$values ('viewer', 'accepted')$$, 'the accepted invite decides role and status');

select * from finish();
rollback;
