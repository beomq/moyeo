begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('67000000-0000-4000-8000-000000000001', 'settle-owner@example.invalid', '{"name":"Owner"}'),
  ('67000000-0000-4000-8000-000000000002', 'settle-first@example.invalid', '{"name":"First"}'),
  ('67000000-0000-4000-8000-000000000003', 'settle-second@example.invalid', '{"name":"Second"}'),
  ('67000000-0000-4000-8000-000000000004', 'settle-third@example.invalid', '{"name":"Third"}');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('67000000-0000-4000-8000-000000000101', 'won fixture', date '2026-01-01', date '2026-01-02', 'KRW', '67000000-0000-4000-8000-000000000001'),
  ('67000000-0000-4000-8000-000000000102', 'dollar fixture', date '2026-01-01', date '2026-01-02', 'USD', '67000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at)
  select trip.id, person.id, case when person.id = trip.created_by then 'owner' else 'editor' end::public.trip_role, 'accepted', now()
  from public.trips trip, auth.users person where trip.id::text like '67%' and person.email like 'settle-%';
insert into public.trip_invites (trip_id, token, role, created_by, expires_at, max_uses) values
  ('67000000-0000-4000-8000-000000000101', 'settle-invite-token', 'editor', '67000000-0000-4000-8000-000000000001', now() + interval '1 day', 10);
insert into public.push_subscriptions (user_id, endpoint, auth, p256dh)
  select id, 'settle-' || id, 'fcm', 'fcm' from auth.users where email like 'settle-%';
delete from public.notifications where trip_id::text like '67%';

create function pg_temp.act_as(p_user text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', '67000000-0000-4000-8000-00000000000' || p_user, true);
$$;
create function pg_temp.trip(p_trip text default '1') returns uuid language sql as $$
  select ('67000000-0000-4000-8000-00000000010' || p_trip)::uuid;
$$;
create function pg_temp.owe(p_from text, p_to text, p_minor bigint, p_trip text default '1') returns void language sql as $$
  select pg_temp.act_as(p_to);
  select public.create_expense_v2(trip.id, null, null, 'shared', p_minor, trip.base_currency, p_minor, 1, 'same_currency',
    null, null, null, null, ('67000000-0000-4000-8000-00000000000' || p_to)::uuid, date '2026-01-01', '{}', 'shared',
    array[('67000000-0000-4000-8000-00000000000' || p_from)::uuid], array[p_minor], gen_random_uuid()::text)
  from public.trips trip where trip.id = pg_temp.trip(p_trip);
$$;
create function pg_temp.settle(p_trip text default '1') returns void language sql as $$
  select pg_temp.act_as('1');
  select public.open_settlement_batch(pg_temp.trip(p_trip),
    (public.preview_trip_settlement(pg_temp.trip(p_trip)) ->> 'revision')::bigint, gen_random_uuid());
$$;
create function pg_temp.call_off() returns void language sql as $$
  select pg_temp.act_as('1');
  select public.request_batch_cancel(batch.id, batch.batch_version, gen_random_uuid())
  from private.settlement_batches batch where batch.trip_id = pg_temp.trip() and batch.status = 'open';
  delete from public.expenses where trip_id = pg_temp.trip();
$$;
create function pg_temp.told(p_trip text default '1') returns text[] language sql as $$
  select array_agg(right(notice.user_id::text, 1) || ' ' || notice.body order by notice.user_id)
  from public.notifications notice where notice.trip_id = pg_temp.trip(p_trip) and notice.type = 'settlement';
$$;
create function pg_temp.pushed(p_trip text default '1') returns text[] language sql as $$
  select array_agg(right(push.recipient_id::text, 1) || ' ' || push.body order by push.recipient_id)
  from public.claim_trip_pushes('67000000-0000-4000-8000-000000000001', pg_temp.trip(p_trip)) push;
$$;

select plan(15);

select pg_temp.owe('2', '3', 1300);
select pg_temp.owe('4', '3', 225);
select pg_temp.owe('4', '1', 75);
select pg_temp.settle();
select is(pg_temp.told(), array[
  '2 Second님에게 보낼 돈이 있어요: 1,300원',
  '4 멤버 2명에게 보낼 돈이 있어요: 300원'
], 'each one who owes is told once and only his own sum');
select is((select array_agg(distinct url) from public.notifications where type = 'settlement' and trip_id = pg_temp.trip()),
  array['/trips/67000000-0000-4000-8000-000000000101?tab=expenses'], 'the notice leads to the expenses');
select is(pg_temp.pushed(), pg_temp.told(), 'the phones say what the list says');
select is(pg_temp.pushed(), null, 'and only once');
select pg_temp.call_off();
select is(pg_temp.pushed(), null, 'calling it off tells nobody anything');
select is(cardinality(pg_temp.told()), 2, 'what was sent stays in the list');
delete from public.notifications where trip_id = pg_temp.trip();

-- Called off before the phones were told.
select pg_temp.owe('2', '3', 500);
select pg_temp.settle();
select pg_temp.call_off();
select is(pg_temp.pushed(), null, 'nobody is asked for the money of a settlement that was called off');
select is(pg_temp.told(), null, 'nor is it left in the list');

-- One of two who were to be paid leaves, and the whole settlement stands still.
select pg_temp.owe('2', '3', 700);
select pg_temp.owe('2', '4', 500);
select pg_temp.settle();
select pg_temp.act_as('4');
delete from public.trip_members where trip_id = pg_temp.trip() and user_id = '67000000-0000-4000-8000-000000000004';
select is(pg_temp.told(), array['2 멤버 2명에게 보낼 돈이 있어요: 1,200원'], 'the notice was waiting');
select pg_temp.act_as('1');
select is(
  pg_temp.pushed(),
  (select array_agg('2 Second님에게 보낼 돈이 있어요: 700원'::text) from jsonb_array_elements(
    public.trip_settlement_snapshot(pg_temp.trip()) -> 'active_batch' -> 'remaining_transfers') route
    where route ->> 'to_user_id' = '67000000-0000-4000-8000-000000000003'),
  'the phone is asked only for what the settlement screen still asks'
);
set local role authenticated;
select pg_temp.act_as('4');
select public.accept_trip_invite('settle-invite-token');
reset role;
select pg_temp.call_off();
delete from public.notifications where trip_id = pg_temp.trip();

-- A part is received before the phones are told. The owner owes as well.
select pg_temp.owe('2', '3', 700);
select pg_temp.owe('2', '4', 500);
select pg_temp.owe('1', '4', 100);
select pg_temp.settle();
select pg_temp.act_as('4');
select public.confirm_settlement_transfer(transfer.id, batch.batch_version, gen_random_uuid())
from private.settlement_transfers transfer join private.settlement_batches batch on batch.id = transfer.batch_id
where batch.trip_id = pg_temp.trip() and batch.status = 'open'
  and transfer.from_user_id = '67000000-0000-4000-8000-000000000002' and transfer.to_user_id = '67000000-0000-4000-8000-000000000004';
select is(pg_temp.pushed(), array['2 Second님에게 보낼 돈이 있어요: 700원'], 'only what is left is asked, and not of the one who started it');
select is(pg_temp.told(), array['2 Second님에게 보낼 돈이 있어요: 700원'], 'and the list says the same');
select is(current_setting('request.jwt.claim.sub', true), '67000000-0000-4000-8000-000000000004', 'taking the notices leaves the caller who he was');

-- In the currency of the trip, and never longer than the sender takes: it counts
-- UTF-16 units, and an emoji is two.
update public.profiles set name = repeat('😀', 300) where id = '67000000-0000-4000-8000-000000000003';
select pg_temp.owe('2', '3', 1225, '2');
select pg_temp.settle('2');
select is(substring((pg_temp.told('2'))[1] from ': (.*)$'), '12.25달러', 'a settlement in a dollar trip is in dollars');
select cmp_ok((select char_length(body) + char_length(regexp_replace(body, '[\u0001-\uFFFF]', '', 'g'))
  from public.notifications where trip_id = pg_temp.trip('2') and type = 'settlement'), '<=', 500, 'a long name does not make the notice too long');

select * from finish();
rollback;
