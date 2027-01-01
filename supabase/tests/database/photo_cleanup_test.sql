begin;

insert into auth.users (id, email) values
  ('61000000-0000-4000-8000-000000000001', 'cleanup-owner@example.invalid'),
  ('61000000-0000-4000-8000-000000000002', 'cleanup-stranger@example.invalid');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('61000000-0000-4000-8000-000000000101', 'cleanup fixture', date '2026-01-01', date '2026-01-04', 'KRW', '61000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('61000000-0000-4000-8000-000000000101', '61000000-0000-4000-8000-000000000001', 'owner', 'accepted', now());
insert into public.photos (id, trip_id, uploaded_by, thumbnail_url, compressed_url, original_url, original_expires_at, taken_at) values
  ('61000000-0000-4000-8000-000000000201', '61000000-0000-4000-8000-000000000101', '61000000-0000-4000-8000-000000000001', 't', 'c', 'expired', now() - interval '1 day', now()),
  ('61000000-0000-4000-8000-000000000202', '61000000-0000-4000-8000-000000000101', '61000000-0000-4000-8000-000000000001', 't', 'c', 'kept', now() + interval '1 day', now());

select plan(5);

set local role anon;
select throws_ok('select * from public.mark_expired_originals_deleted()', '42501', null, 'a signed-out caller cannot run the photo cleanup');

set local role authenticated;
select set_config('request.jwt.claim.sub', '61000000-0000-4000-8000-000000000002', true);
select throws_ok('select * from public.mark_expired_originals_deleted()', '42501', null, 'a stranger cannot run the photo cleanup');
select set_config('request.jwt.claim.sub', '61000000-0000-4000-8000-000000000001', true);
select throws_ok('select * from public.mark_expired_originals_deleted()', '42501', null, 'a trip owner cannot run the photo cleanup');

set local role service_role;
select results_eq('select id from public.mark_expired_originals_deleted()', array['61000000-0000-4000-8000-000000000201'::uuid], 'the cleanup worker clears only expired originals');
reset role;
select is((select original_url from public.photos where id = '61000000-0000-4000-8000-000000000202'), 'kept', 'an original that has not expired stays');

select * from finish();
rollback;
