begin;

insert into auth.users (id, email) values
  ('50000000-0000-4000-8000-000000000001', 'task5-owner@example.invalid'),
  ('50000000-0000-4000-8000-000000000002', 'task5-editor@example.invalid'),
  ('50000000-0000-4000-8000-000000000003', 'task5-viewer@example.invalid'),
  ('50000000-0000-4000-8000-000000000004', 'task5-pending@example.invalid'),
  ('50000000-0000-4000-8000-000000000005', 'task5-outsider@example.invalid');
insert into public.trips (id, title, start_date, end_date, base_currency, created_by) values ('50000000-0000-4000-8000-000000000101', 'task5 invite authorization fixture', date '2026-01-01', date '2026-01-02', 'KRW', '50000000-0000-4000-8000-000000000001');
insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('50000000-0000-4000-8000-000000000101', '50000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('50000000-0000-4000-8000-000000000101', '50000000-0000-4000-8000-000000000002', 'editor', 'accepted', now()),
  ('50000000-0000-4000-8000-000000000101', '50000000-0000-4000-8000-000000000003', 'viewer', 'accepted', now()),
  ('50000000-0000-4000-8000-000000000101', '50000000-0000-4000-8000-000000000004', 'viewer', 'pending', null);
insert into public.trip_invites (trip_id, token, email, role, expires_at, max_uses, used_count, is_active, created_by) values
  ('50000000-0000-4000-8000-000000000101', 'task5-replay-token', 'task5-pending@example.invalid', 'editor', now() + interval '1 day', 1, 0, true, '50000000-0000-4000-8000-000000000001'),
  ('50000000-0000-4000-8000-000000000101', 'task5-expired-token', null, 'viewer', now() - interval '1 second', 1, 0, true, '50000000-0000-4000-8000-000000000001'),
  ('50000000-0000-4000-8000-000000000101', 'task5-exhausted-token', null, 'viewer', now() + interval '1 day', 1, 1, true, '50000000-0000-4000-8000-000000000001'),
  ('50000000-0000-4000-8000-000000000101', 'task5-legacy-owner-token', null, 'owner', now() + interval '1 day', 1, 0, true, '50000000-0000-4000-8000-000000000001');

create or replace function pg_temp.issue_succeeds(p_trip_id uuid, p_role text, p_email text, p_expires_at timestamptz, p_max_uses integer) returns boolean language plpgsql security invoker as $$
declare issued_token text;
begin
  execute 'select public.create_trip_invite($1, $2::public.trip_role, $3, $4, $5)' into issued_token using p_trip_id, p_role, p_email, p_expires_at, p_max_uses;
  return issued_token ~ '^[A-Za-z0-9_-]{22}$';
exception when undefined_function or insufficient_privilege or raise_exception then return false;
end;
$$;
create or replace function pg_temp.accept_succeeds(p_token text, p_trip_id uuid) returns boolean language plpgsql security invoker as $$
begin
  return public.accept_trip_invite(p_token) = p_trip_id;
exception when insufficient_privilege or raise_exception then return false;
end;
$$;

select plan(29);
select ok(exists (select 1 from pg_catalog.pg_proc function where function.oid = to_regprocedure('public.create_trip_invite(uuid,public.trip_role,text,timestamptz,integer)') and function.prosecdef and function.prorettype = 'text'::regtype and function.proconfig = array['search_path=pg_catalog, public']::text[] and function.proowner = 'postgres'::regrole), 'issuance RPC is a postgres-owned hardened security definer returning one text token');
select ok(exists (select 1 from pg_catalog.pg_proc function where function.oid = to_regprocedure('public.revoke_trip_invite(uuid,text)') and function.prosecdef and function.prorettype = 'void'::regtype and function.proconfig = array['search_path=pg_catalog, public']::text[] and function.proowner = 'postgres'::regrole), 'revocation RPC is a postgres-owned hardened capability operation without metadata output');
select ok(exists (select 1 from pg_catalog.pg_proc function where function.oid = to_regprocedure('public.accept_trip_invite(text)') and function.prosecdef and function.prorettype = 'uuid'::regtype and function.proconfig = array['search_path=pg_catalog, public']::text[] and function.proowner = 'postgres'::regrole), 'redemption remains a hardened UUID-only security definer');
select ok(not exists (select 1 from pg_catalog.pg_policies where schemaname = 'public' and tablename = 'trip_invites') and not has_table_privilege('authenticated', 'public.trip_invites', 'SELECT') and not has_table_privilege('authenticated', 'public.trip_invites', 'INSERT') and not has_table_privilege('authenticated', 'public.trip_invites', 'UPDATE') and not has_table_privilege('authenticated', 'public.trip_invites', 'DELETE'), 'Task 4 direct invite table denial remains exact');
select ok(coalesce(has_function_privilege('authenticated', to_regprocedure('public.create_trip_invite(uuid,public.trip_role,text,timestamptz,integer)'), 'EXECUTE'), false) and not coalesce(has_function_privilege('anon', to_regprocedure('public.create_trip_invite(uuid,public.trip_role,text,timestamptz,integer)'), 'EXECUTE'), false), 'issuance RPC is authenticated-only');

set local role authenticated;
select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
select ok(pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'editor', ' OWNER-ISSUE@EXAMPLE.INVALID ', now() + interval '2 days', 1), 'accepted owner can issue a permitted editor invite');
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'owner', null, null, null), 'owner cannot issue an owner invite');
select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000002', true);
select ok(pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, null, null), 'accepted editor can issue a permitted viewer invite');
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'owner', null, null, null), 'editor cannot issue an owner invite');
select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000003', true);
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, null, null), 'accepted viewer cannot issue an invite');
select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000004', true);
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, null, null), 'pending member cannot issue an invite');
select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000005', true);
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, null, null), 'outsider cannot issue an invite');

reset role;
select is((select count(*) from public.trip_invites where trip_id = '50000000-0000-4000-8000-000000000101' and created_by = '50000000-0000-4000-8000-000000000001' and email = 'owner-issue@example.invalid' and role = 'editor' and max_uses = 1), 1::bigint, 'owner issuance derives the creator and normalizes its bounded email input');
select is((select count(*) from public.trip_invites where trip_id = '50000000-0000-4000-8000-000000000101' and created_by = '50000000-0000-4000-8000-000000000002' and email is null and role = 'viewer' and max_uses = 10), 1::bigint, 'editor issuance derives the creator and applies the bounded default use limit');

set local role authenticated;
select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', 'not an email', null, null), 'malformed optional email is rejected');
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, now() - interval '1 second', null), 'expired optional expiry is rejected');
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, now() + interval '31 days', null), 'overlong optional expiry is rejected');
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, null, 0), 'nonpositive optional use limit is rejected');
select ok(not pg_temp.issue_succeeds('50000000-0000-4000-8000-000000000101', 'viewer', null, null, 11), 'excessive optional use limit is rejected');

select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000005', true);
select ok(not pg_temp.accept_succeeds('task5-replay-token', '50000000-0000-4000-8000-000000000101'), 'email-mismatched actor cannot redeem a targeted invite');
select ok(not pg_temp.accept_succeeds('task5-expired-token', '50000000-0000-4000-8000-000000000101'), 'expired invite cannot be redeemed');
select ok(not pg_temp.accept_succeeds('task5-exhausted-token', '50000000-0000-4000-8000-000000000101'), 'exhausted invite cannot be redeemed');
select ok(not pg_temp.accept_succeeds('task5-legacy-owner-token', '50000000-0000-4000-8000-000000000101'), 'legacy owner-role invite cannot escalate a recipient');
select set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000004', true);
select ok(pg_temp.accept_succeeds('task5-replay-token', '50000000-0000-4000-8000-000000000101'), 'target recipient redeems the permitted invite once');
select ok(pg_temp.accept_succeeds('task5-replay-token', '50000000-0000-4000-8000-000000000101'), 'same recipient replay is idempotent after the use limit is reached');

reset role;
select is((select role::text from public.trip_members where trip_id = '50000000-0000-4000-8000-000000000101' and user_id = '50000000-0000-4000-8000-000000000004'), 'editor', 'pending conflict receives the invite permitted role exactly');
select is((select status::text from public.trip_members where trip_id = '50000000-0000-4000-8000-000000000101' and user_id = '50000000-0000-4000-8000-000000000004'), 'accepted', 'pending conflict receives accepted status exactly');
select is((select used_count from public.trip_invites where token = 'task5-replay-token'), 1, 'same-recipient replay never over-consumes the invite use limit');
select is((select count(*) from public.trip_members where trip_id = '50000000-0000-4000-8000-000000000101' and user_id = '50000000-0000-4000-8000-000000000005' and role = 'owner'), 0::bigint, 'legacy owner-role redemption never creates an owner membership');

select * from finish();
rollback;
