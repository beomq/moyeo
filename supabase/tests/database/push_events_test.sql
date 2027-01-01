begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('66000000-0000-4000-8000-000000000001', 'events-owner@example.invalid', '{"name":"Owner"}'),
  ('66000000-0000-4000-8000-000000000002', 'events-first@example.invalid', '{"name":"First"}'),
  ('66000000-0000-4000-8000-000000000003', 'events-second@example.invalid', '{"name":"Second"}'),
  ('66000000-0000-4000-8000-000000000004', 'events-joiner@example.invalid', '{"name":"Joiner"}'),
  ('66000000-0000-4000-8000-000000000005', 'events-outsider@example.invalid', '{"name":"Outsider"}'),
  ('66000000-0000-4000-8000-000000000006', 'events-sixth@example.invalid', '{"name":"Sixth"}');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('66000000-0000-4000-8000-000000000101', 'events fixture', date '2026-01-01', date '2026-01-02', 'KRW', '66000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('66000000-0000-4000-8000-000000000101', '66000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('66000000-0000-4000-8000-000000000101', '66000000-0000-4000-8000-000000000002', 'editor', 'accepted', now()),
  ('66000000-0000-4000-8000-000000000101', '66000000-0000-4000-8000-000000000003', 'editor', 'accepted', now());
insert into public.trip_invites (trip_id, token, role, created_by, expires_at, max_uses) values
  ('66000000-0000-4000-8000-000000000101', 'events-invite-token', 'editor', '66000000-0000-4000-8000-000000000001', now() + interval '1 day', 10);
delete from public.notifications where trip_id = '66000000-0000-4000-8000-000000000101';
insert into public.push_subscriptions (user_id, endpoint, auth, p256dh)
  select id, 'phone-' || id, 'fcm', 'fcm' from auth.users where email like 'events-%';

create function pg_temp.act_as(p_user text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', '66000000-0000-4000-8000-00000000000' || p_user, true);
$$;
create function pg_temp.told(p_type text) returns text[] language sql as $$
  select array_agg(right(notice.user_id::text, 1) || ' ' || notice.body || ' ' || coalesce(replace(notice.url, notice.trip_id::text, 'T'), '')
    order by notice.user_id)
  from public.notifications notice
  where notice.trip_id = '66000000-0000-4000-8000-000000000101' and notice.type = p_type;
$$;
create function pg_temp.pushed(p_actor text default '1') returns text[] language sql as $$
  select array_agg(right(push.recipient_id::text, 1) order by push.recipient_id)
  from public.claim_trip_pushes(
    ('66000000-0000-4000-8000-00000000000' || p_actor)::uuid, '66000000-0000-4000-8000-000000000101') push;
$$;
create function pg_temp.ask(p_from text, p_of text, p_title text, p_times integer default 1) returns void language sql as $$
  select pg_temp.act_as(p_from);
  insert into public.expenses (trip_id, title, total_amount, currency, fx_rate, paid_by, expense_date, created_by, usage_type, memo)
  select '66000000-0000-4000-8000-000000000101', p_title, 50000, 'KRW', 1, ('66000000-0000-4000-8000-00000000000' || p_of)::uuid, date '2026-01-01',
    ('66000000-0000-4000-8000-00000000000' || p_from)::uuid, 'shared', '{"isDeposit":true,"isRequest":true}'
  from generate_series(1, p_times);
$$;
create function pg_temp.claim_denied(p_actor text) returns boolean language plpgsql as $$
begin
  perform pg_temp.pushed(p_actor);
  return false;
exception when insufficient_privilege then
  return true;
end;
$$;

select plan(34);

-- Joining.
set local role authenticated;
select pg_temp.act_as('4');
select is(public.accept_trip_invite('events-invite-token'), '66000000-0000-4000-8000-000000000101'::uuid, 'joining answers as before');
select public.accept_trip_invite('events-invite-token');
reset role;
select is(pg_temp.told('member_join'), array[
  '1 Joiner님이 여행에 참여했어요. /trips/T',
  '2 Joiner님이 여행에 참여했어요. /trips/T',
  '3 Joiner님이 여행에 참여했어요. /trips/T'
], 'everybody but the one who joined is told once');
select ok(pg_temp.claim_denied('5'), 'an outsider sends nothing');
select is(pg_temp.pushed('4'), array['1', '2', '3'], 'a join goes to the phones of the others');
select is(pg_temp.pushed('4'), null, 'nothing goes out twice');

-- Leaving and coming back.
set local role authenticated;
select pg_temp.act_as('4');
delete from public.trip_members where trip_id = '66000000-0000-4000-8000-000000000101' and user_id = '66000000-0000-4000-8000-000000000004';
select public.accept_trip_invite('events-invite-token');
reset role;
select is((select count(*) from public.notifications where type = 'member_join' and trip_id = '66000000-0000-4000-8000-000000000101'), 3::bigint, 'coming back is not told again');

-- Asking for a deposit.
select pg_temp.act_as('1');
insert into public.expenses (id, trip_id, title, total_amount, currency, fx_rate, paid_by, expense_date, created_by, usage_type, memo) values
  ('66000000-0000-4000-8000-000000000201', '66000000-0000-4000-8000-000000000101', 'Fund', 50000, 'KRW', 1, '66000000-0000-4000-8000-000000000002', date '2026-01-01', '66000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('66000000-0000-4000-8000-000000000202', '66000000-0000-4000-8000-000000000101', 'Own', 50000, 'KRW', 1, '66000000-0000-4000-8000-000000000001', date '2026-01-01', '66000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true,"isRequest":true}'),
  ('66000000-0000-4000-8000-000000000203', '66000000-0000-4000-8000-000000000101', 'Paid', 50000, 'KRW', 1, '66000000-0000-4000-8000-000000000002', date '2026-01-01', '66000000-0000-4000-8000-000000000001', 'shared', '{"isDeposit":true}'),
  ('66000000-0000-4000-8000-000000000204', '66000000-0000-4000-8000-000000000101', 'isRequest', 50000, 'KRW', 1, '66000000-0000-4000-8000-000000000002', date '2026-01-01', '66000000-0000-4000-8000-000000000001', 'shared', 'isRequest, not JSON');
select is(pg_temp.told('deposit_request'), array[
  '2 Owner님이 회비를 보내 달라고 했어요: "Fund" · 50,000원 /trips/T?tab=expenses'
], 'only the one who is asked for a deposit is told');

select pg_temp.ask('1', '2', 'Again');
select pg_temp.ask('1', '4', 'Joiner too');

-- Settings decide about the phone, not about the list.
set local role authenticated;
select pg_temp.act_as('2');
insert into public.notification_settings (user_id, money_request) values ('66000000-0000-4000-8000-000000000002', false);
select is((select count(*) from public.notification_settings), 1::bigint, 'one sees only his own settings');
select pg_temp.act_as('4');
select is((select count(*) from public.notification_settings), 0::bigint, 'the settings of others are hidden');
select throws_ok($$insert into public.notification_settings (user_id, push_enabled) values ('66000000-0000-4000-8000-000000000003', false)$$, '42501', null, 'nobody switches off the phone of another');
select throws_ok($$select * from public.claim_trip_pushes('66000000-0000-4000-8000-000000000001', '66000000-0000-4000-8000-000000000101')$$, '42501', null, 'the app cannot read what goes to others');
reset role;
select is(pg_temp.pushed(), array['4'], 'money requests stay off the phone of the one who switched them off');
select is((select count(*) from public.notifications where user_id = '66000000-0000-4000-8000-000000000002' and type <> 'member_join'), 2::bigint, 'the list still has them');
update public.notification_settings set money_request = true where user_id = '66000000-0000-4000-8000-000000000002';
select is(pg_temp.pushed(), array['2', '2'], 'switched on again, what is still asked of him goes');

-- A kind that is switched off does not use up the limit of another.
update public.notification_settings set money_request = false where user_id = '66000000-0000-4000-8000-000000000002';
select pg_temp.ask('1', '2', 'Withdrawn', 10);
set local role authenticated;
select pg_temp.act_as('6');
select public.accept_trip_invite('events-invite-token');
reset role;
select is(pg_temp.pushed(), array['1', '2', '3', '4'], 'the kind one wants arrives beside ten he does not want');
select is((select count(*) from public.notifications where user_id = '66000000-0000-4000-8000-000000000002' and pushed_at is null), 10::bigint, 'what was not sent is not marked as sent');

-- A request taken back.
update public.notification_settings set money_request = true where user_id = '66000000-0000-4000-8000-000000000002';
delete from public.expenses where title = 'Withdrawn';
select is(pg_temp.pushed(), null, 'a deleted request is not sent');
select is((select count(*) from public.notifications where body like '%Withdrawn%'), 0::bigint, 'nor left in the list');

-- What is late, and what is too much.
select pg_temp.ask('1', '3', 'Late');
update public.notifications set created_at = now() - interval '2 hours' where body like '%Late%';
select is(pg_temp.pushed(), null, 'what nobody sent within an hour stays in the list only');
select is((select count(*) from public.notifications where body like '%Late%'), 1::bigint, 'it is still in the list');
delete from public.expenses where title = 'Late';
select pg_temp.pushed();
select is((select count(*) from public.notifications where body like '%Late%'), 0::bigint, 'and leaves it once the request is gone, however old it is');
select pg_temp.ask('1', '3', 'Many', 15);
select is(cardinality(pg_temp.pushed()), 8, 'a phone gets at most ten a minute from one trip');
select is(pg_temp.pushed(), null, 'also when it is asked again at once');
update public.notifications set pushed_at = now() - interval '2 minutes' where pushed_at is not null;
select is(cardinality(pg_temp.pushed()), 7, 'the others have their turn a minute later');

-- All off, and no phone.
insert into public.notification_settings (user_id, push_enabled) values ('66000000-0000-4000-8000-000000000001', false);
select pg_temp.ask('2', '1', 'Silent');
select is(pg_temp.pushed(), null, 'all off means nothing arrives');
update public.notification_settings set push_enabled = true;
delete from public.push_subscriptions where user_id = '66000000-0000-4000-8000-000000000001';
select is(pg_temp.pushed(), null, 'without a phone nothing goes out');
insert into public.push_subscriptions (user_id, endpoint, auth, p256dh) values ('66000000-0000-4000-8000-000000000001', 'phone-new', 'fcm', 'fcm');
select is(pg_temp.pushed(), array['1'], 'nor is it marked as sent before there is one');

-- A trip one left, and a person who is gone.
delete from public.trip_members where trip_id = '66000000-0000-4000-8000-000000000101' and user_id = '66000000-0000-4000-8000-000000000003';
select is((select count(*) from public.notifications where user_id = '66000000-0000-4000-8000-000000000003'), 0::bigint, 'nothing is left about a trip one left');
delete from public.expenses where title = 'Joiner too';
delete from public.trip_members where user_id = '66000000-0000-4000-8000-000000000004';
delete from public.profiles where id = '66000000-0000-4000-8000-000000000004';
select is((select count(*) from public.notifications where body like '%Joiner%'), 0::bigint, 'a deleted account takes its name along');

-- Gone and back before anything was sent.
delete from public.notifications where trip_id = '66000000-0000-4000-8000-000000000101';
insert into public.trip_invites (trip_id, token, role, created_by, expires_at, max_uses) values
  ('66000000-0000-4000-8000-000000000101', 'events-invite-again', 'editor', '66000000-0000-4000-8000-000000000001', now() + interval '1 day', 10);
set local role authenticated;
select pg_temp.act_as('3');
select public.accept_trip_invite('events-invite-again');
reset role;
select pg_temp.ask('1', '3', 'Before');
set local role authenticated;
select pg_temp.act_as('3');
delete from public.trip_members where trip_id = '66000000-0000-4000-8000-000000000101' and user_id = '66000000-0000-4000-8000-000000000003';
reset role;
select is(pg_temp.pushed(), null, 'nobody is told late that somebody came who has left again');
set local role authenticated;
select public.accept_trip_invite('events-invite-again');
reset role;
select is(pg_temp.pushed(), array['1', '2', '6'], 'who comes back gets nothing old, and the others one notice');

-- The owner of a notice may mark it as read and change nothing else.
set local role authenticated;
select pg_temp.act_as('2');
select lives_ok($$update public.notifications set is_read = true where user_id = '66000000-0000-4000-8000-000000000002'$$, 'a notice can be marked as read');
select throws_ok($$update public.notifications set body = 'forged', pushed_at = null where user_id = '66000000-0000-4000-8000-000000000002'$$, '42501', null, 'its text and its sending cannot be changed');
reset role;

-- A notice that cannot be written does not stop the join.
alter table public.notifications add constraint broken check (type <> 'member_join') not valid;
set local role authenticated;
select pg_temp.act_as('5');
select is(public.accept_trip_invite('events-invite-token'), '66000000-0000-4000-8000-000000000101'::uuid, 'a failing notice does not fail the join');
reset role;

select * from finish();
rollback;
