begin;

insert into auth.users (id, email) values
  ('60000000-0000-4000-8000-000000000001', 'preview-owner@example.invalid'),
  ('60000000-0000-4000-8000-000000000002', 'preview-member@example.invalid'),
  ('60000000-0000-4000-8000-000000000003', 'preview-pending@example.invalid'),
  ('60000000-0000-4000-8000-000000000004', 'preview-departed@example.invalid'),
  ('60000000-0000-4000-8000-000000000005', 'preview-stranger@example.invalid');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values
  ('60000000-0000-4000-8000-000000000101', 'invite preview fixture', date '2026-01-01', date '2026-01-04', 'KRW', '60000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('60000000-0000-4000-8000-000000000101', '60000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('60000000-0000-4000-8000-000000000101', '60000000-0000-4000-8000-000000000002', 'viewer', 'accepted', now()),
  ('60000000-0000-4000-8000-000000000101', '60000000-0000-4000-8000-000000000003', 'viewer', 'pending', null),
  ('60000000-0000-4000-8000-000000000101', '60000000-0000-4000-8000-000000000004', 'viewer', 'accepted', now());
-- Leaving and being removed both delete the membership row.
delete from public.trip_members
where trip_id = '60000000-0000-4000-8000-000000000101'
  and user_id = '60000000-0000-4000-8000-000000000004';
insert into public.trip_invites (trip_id, token, email, role, expires_at, max_uses, used_count, is_active, created_by) values
  ('60000000-0000-4000-8000-000000000101', 'preview-live', null, 'editor', now() + interval '1 day', 1, 0, true, '60000000-0000-4000-8000-000000000001'),
  ('60000000-0000-4000-8000-000000000101', 'preview-ended', null, 'editor', now() - interval '1 second', 1, 0, true, '60000000-0000-4000-8000-000000000001'),
  ('60000000-0000-4000-8000-000000000101', 'preview-used-up', null, 'editor', now() + interval '1 day', 1, 1, true, '60000000-0000-4000-8000-000000000001'),
  ('60000000-0000-4000-8000-000000000101', 'preview-disabled', null, 'editor', now() + interval '1 day', 1, 0, false, '60000000-0000-4000-8000-000000000001'),
  ('60000000-0000-4000-8000-000000000101', 'preview-owner-role', null, 'owner', now() + interval '1 day', 1, 0, true, '60000000-0000-4000-8000-000000000001'),
  ('60000000-0000-4000-8000-000000000101', 'preview-email', ' PREVIEW-STRANGER@example.invalid ', 'editor', now() + interval '1 day', 1, 0, true, '60000000-0000-4000-8000-000000000001'),
  ('60000000-0000-4000-8000-000000000101', 'preview-email-ended', 'preview-stranger@example.invalid', 'editor', now() - interval '1 second', 1, 0, true, '60000000-0000-4000-8000-000000000001');

create or replace function pg_temp.preview(p_token text) returns jsonb language plpgsql security invoker as $$
begin
  return public.preview_trip_invite(p_token);
exception
  when raise_exception then return jsonb_build_object('refused', sqlerrm);
  when undefined_function or insufficient_privilege then return jsonb_build_object('refused', sqlstate);
end;
$$;
create or replace function pg_temp.card(p_is_member boolean) returns jsonb language sql immutable as $$
  select jsonb_build_object('title', 'invite preview fixture', 'start_date', '2026-01-01', 'end_date', '2026-01-04', 'is_member', p_is_member)
    || case when p_is_member then jsonb_build_object('trip_id', '60000000-0000-4000-8000-000000000101') else '{}'::jsonb end;
$$;

select plan(32);
select ok(exists (select 1 from pg_catalog.pg_proc function where function.oid = to_regprocedure('public.preview_trip_invite(text)') and function.prosecdef and function.provolatile = 's' and function.prorettype = 'jsonb'::regtype and function.proconfig = array['search_path=pg_catalog, public']::text[] and function.proowner = 'postgres'::regrole), 'preview RPC is a postgres-owned hardened security definer that cannot write or lock rows');
select ok(coalesce(has_function_privilege('authenticated', to_regprocedure('public.preview_trip_invite(text)'), 'EXECUTE'), false), 'authenticated can execute the preview');
select ok(not coalesce(has_function_privilege('anon', to_regprocedure('public.preview_trip_invite(text)'), 'EXECUTE'), true), 'anon cannot execute the preview');
select ok(not coalesce(has_function_privilege('service_role', to_regprocedure('public.preview_trip_invite(text)'), 'EXECUTE'), true), 'service_role cannot execute the preview');
select ok(not exists (
  select 1
  from pg_catalog.pg_proc function
  cross join lateral pg_catalog.aclexplode(
    coalesce(function.proacl, pg_catalog.acldefault('f', function.proowner))
  ) privilege
  where function.oid = to_regprocedure('public.preview_trip_invite(text)')
    and privilege.grantee = 0
    and privilege.privilege_type = 'EXECUTE'
), 'public cannot execute the preview');

set local role anon;
select is(pg_temp.preview('preview-live'), '{"refused": "42501"}'::jsonb, 'anonymous caller is denied');

set local role authenticated;
select set_config('request.jwt.claim.sub', '', true);
select is(pg_temp.preview('preview-live'), '{"refused": "not_authenticated"}'::jsonb, 'caller without an identity is refused');

select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000005', true);
select is(pg_temp.preview('preview-live'), pg_temp.card(false), 'stranger sees only name, days and non-membership');
select is(pg_temp.preview('preview-email'), pg_temp.card(false), 'targeted recipient matches regardless of case and spaces');
select is(pg_temp.preview('preview-ended'), '{"refused": "invite_unavailable"}'::jsonb, 'stranger is refused an ended invite');
select is(pg_temp.preview('preview-used-up'), '{"refused": "invite_unavailable"}'::jsonb, 'stranger is refused a used up invite');
select is(pg_temp.preview('preview-disabled'), '{"refused": "invite_unavailable"}'::jsonb, 'stranger is refused a disabled invite');
select is(pg_temp.preview('preview-owner-role'), '{"refused": "invite_unavailable"}'::jsonb, 'stranger is refused a legacy owner-role invite');
select is(pg_temp.preview('preview-unknown'), '{"refused": "invite_unavailable"}'::jsonb, 'unknown token is refused');
select is(pg_temp.preview('preview live'), '{"refused": "invite_unavailable"}'::jsonb, 'malformed token is refused');
select is(pg_temp.preview(repeat('a', 129)), '{"refused": "invite_unavailable"}'::jsonb, 'overlong token is refused');
select is(pg_temp.preview(null), '{"refused": "invite_unavailable"}'::jsonb, 'missing token is refused');
select is((select count(*) from public.trips where id = '60000000-0000-4000-8000-000000000101'), 0::bigint, 'preview does not open the trip to a stranger');

select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000003', true);
select is(pg_temp.preview('preview-live'), pg_temp.card(false), 'pending member is not a member and gets no trip id');
select is(pg_temp.preview('preview-ended'), '{"refused": "invite_unavailable"}'::jsonb, 'pending member is refused an ended invite');
select is(pg_temp.preview('preview-email'), '{"refused": "invite_email_mismatch"}'::jsonb, 'wrong email is refused without trip data');
select is(pg_temp.preview('preview-email-ended'), '{"refused": "invite_unavailable"}'::jsonb, 'an ended invite does not reveal that it was targeted');

select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000004', true);
select is(pg_temp.preview('preview-live'), pg_temp.card(false), 'departed member is not a member and gets no trip id');
select is(pg_temp.preview('preview-ended'), '{"refused": "invite_unavailable"}'::jsonb, 'departed member is refused an ended invite');

select set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000002', true);
select is(pg_temp.preview('preview-live'), pg_temp.card(true), 'accepted member gets the trip id');
select is(pg_temp.preview('preview-ended'), pg_temp.card(true), 'accepted member is recognized on an ended invite');
select is(pg_temp.preview('preview-used-up'), pg_temp.card(true), 'accepted member is recognized on a used up invite');
select is(pg_temp.preview('preview-disabled'), '{"refused": "invite_unavailable"}'::jsonb, 'accepted member is refused a disabled invite');
select is(pg_temp.preview('preview-owner-role'), '{"refused": "invite_unavailable"}'::jsonb, 'accepted member is refused a legacy owner-role invite');
select is(pg_temp.preview('preview-email'), '{"refused": "invite_email_mismatch"}'::jsonb, 'accepted member with the wrong email is refused');
select is(pg_temp.preview('preview-email-ended'), '{"refused": "invite_email_mismatch"}'::jsonb, 'expiry bypass does not skip the email check');

reset role;
select is((select sum(used_count) from public.trip_invites where trip_id = '60000000-0000-4000-8000-000000000101'), 1::bigint, 'previews never count as uses');

select * from finish();
rollback;
