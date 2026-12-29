begin;

insert into auth.users (id, email) values
  ('40000000-0000-4000-8000-000000000001', 'task4-owner@example.invalid'),
  ('40000000-0000-4000-8000-000000000002', 'task4-member@example.invalid'),
  ('40000000-0000-4000-8000-000000000003', 'task4-pending-actor@example.invalid'),
  ('40000000-0000-4000-8000-000000000004', 'task4-pending-subject@example.invalid'),
  ('40000000-0000-4000-8000-000000000005', 'task4-invite-only@example.invalid'),
  ('40000000-0000-4000-8000-000000000006', 'task4-outsider@example.invalid'),
  ('40000000-0000-4000-8000-000000000007', 'task4-other-trip@example.invalid');

insert into public.trips (
  id, title, start_date, end_date, base_currency, created_by
) values
  (
    '40000000-0000-4000-8000-000000000101',
    'task4 authorization fixture',
    date '2026-01-01',
    date '2026-01-02',
    'KRW',
    '40000000-0000-4000-8000-000000000001'
  ),
  (
    '40000000-0000-4000-8000-000000000102',
    'task4 separate accepted trip',
    date '2026-01-03',
    date '2026-01-04',
    'KRW',
    '40000000-0000-4000-8000-000000000007'
  );

insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
  ('40000000-0000-4000-8000-000000000101', '40000000-0000-4000-8000-000000000001', 'owner', 'accepted', now()),
  ('40000000-0000-4000-8000-000000000101', '40000000-0000-4000-8000-000000000002', 'viewer', 'accepted', now()),
  ('40000000-0000-4000-8000-000000000101', '40000000-0000-4000-8000-000000000003', 'viewer', 'pending', null),
  ('40000000-0000-4000-8000-000000000101', '40000000-0000-4000-8000-000000000004', 'viewer', 'pending', null),
  ('40000000-0000-4000-8000-000000000102', '40000000-0000-4000-8000-000000000007', 'owner', 'accepted', now());

insert into public.trip_invites (
  id, trip_id, token, email, role, expires_at, max_uses, used_count, is_active, created_by
) values (
  '40000000-0000-4000-8000-000000000201',
  '40000000-0000-4000-8000-000000000101',
  'task4-valid-redemption-token',
  'task4-invite-only@example.invalid',
  'viewer',
  timestamptz '2099-01-01 00:00:00+00',
  1,
  0,
  true,
  '40000000-0000-4000-8000-000000000001'
);

insert into public.expenses (
  id, trip_id, title, total_amount, currency, fx_rate, paid_by, split_type,
  expense_date, created_by, usage_type, visibility
) values (
  '40000000-0000-4000-8000-000000000301',
  '40000000-0000-4000-8000-000000000101',
  'task4 accepted-member expense',
  100,
  'KRW',
  1,
  '40000000-0000-4000-8000-000000000001',
  'equal',
  date '2026-01-01',
  '40000000-0000-4000-8000-000000000001',
  'shared',
  'trip'
);

create or replace function pg_temp.visible_profile_count(p_profile_id uuid)
returns integer
language plpgsql
security invoker
as $$
declare
  row_count integer;
begin
  select count(*) into row_count from public.profiles where id = p_profile_id;
  return row_count;
exception when insufficient_privilege then
  return -1;
end;
$$;

create or replace function pg_temp.visible_profile_total()
returns integer
language plpgsql
security invoker
as $$
declare
  row_count integer;
begin
  select count(*) into row_count from public.profiles;
  return row_count;
exception when insufficient_privilege then
  return -1;
end;
$$;

create or replace function pg_temp.visible_trip_count(p_trip_id uuid)
returns integer
language plpgsql
security invoker
as $$
declare
  row_count integer;
begin
  select count(*) into row_count from public.trips where id = p_trip_id;
  return row_count;
exception when insufficient_privilege then
  return -1;
end;
$$;

create or replace function pg_temp.visible_invite_count(p_trip_id uuid)
returns integer
language plpgsql
security invoker
as $$
declare
  row_count integer;
begin
  select count(*) into row_count from public.trip_invites where trip_id = p_trip_id;
  return row_count;
exception when insufficient_privilege then
  return -1;
end;
$$;

create or replace function pg_temp.visible_expense_count(p_trip_id uuid)
returns integer
language plpgsql
security invoker
as $$
declare
  row_count integer;
begin
  select count(*) into row_count from public.expenses where trip_id = p_trip_id;
  return row_count;
exception when insufficient_privilege then
  return -1;
end;
$$;

create or replace function pg_temp.visible_member_display_ids(p_trip_id uuid)
returns uuid[]
language plpgsql
security invoker
as $$
declare
  display_ids uuid[];
begin
  execute $query$
    select coalesce(array_agg(display.id order by display.id), '{}'::uuid[])
    from public.list_trip_member_displays($1) as display
  $query$
  into display_ids
  using p_trip_id;
  return display_ids;
exception
  when undefined_function or insufficient_privilege then
    return null;
end;
$$;

create or replace function pg_temp.invite_mutation_allowed(p_mutation text)
returns boolean
language plpgsql
security invoker
as $$
begin
  case p_mutation
    when 'insert' then
      insert into public.trip_invites (
        id, trip_id, token, email, role, expires_at, max_uses, used_count, is_active, created_by
      ) values (
        '40000000-0000-4000-8000-000000000202',
        '40000000-0000-4000-8000-000000000101',
        'task4-prohibited-direct-insert',
        null,
        'viewer',
        timestamptz '2099-01-02 00:00:00+00',
        1,
        0,
        true,
        '40000000-0000-4000-8000-000000000001'
      );
    when 'update' then
      update public.trip_invites
      set is_active = false
      where id = '40000000-0000-4000-8000-000000000201';
    when 'delete' then
      delete from public.trip_invites
      where id = '40000000-0000-4000-8000-000000000201';
    else
      raise exception 'unsupported_mutation';
  end case;
  return true;
exception when insufficient_privilege then
  return false;
end;
$$;

select plan(53);

select is(
  (
    select coalesce(
      array_agg(
        policyname || ':' || cmd || ':' || array_to_string(roles, ',') || ':' ||
        coalesce(qual, '') || ':' || coalesce(with_check, '')
        order by policyname
      ),
      '{}'::text[]
    )
    from pg_catalog.pg_policies
    where schemaname = 'public' and tablename = 'profiles'
      and roles && array['public','anon','authenticated']::name[]
  ),
  array[
    'profiles_insert_self:INSERT:public::(id = auth.uid())',
    'profiles_read_self:SELECT:authenticated:(id = auth.uid()):',
    'profiles_update_self:UPDATE:public:(id = auth.uid()):(id = auth.uid())'
  ]::text[],
  'profiles has the exact self-only approved policy set'
);

select ok(
  to_regprocedure('public.can_read_profile(uuid)') is null,
  'legacy co-member profile reader is absent'
);

select is(
  (
    select coalesce(
      array_agg(
        policyname || ':' || cmd || ':' || array_to_string(roles, ',') || ':' ||
        coalesce(qual, '') || ':' || coalesce(with_check, '')
        order by policyname
      ),
      '{}'::text[]
    )
    from pg_catalog.pg_policies
    where schemaname = 'public' and tablename = 'trips'
      and roles && array['public','anon','authenticated']::name[]
  ),
  array[
    'trips_delete_owner:DELETE:public:(trip_role(id) = ''owner''::text):',
    'trips_read_members:SELECT:authenticated:is_trip_member(id):',
    'trips_update_owner:UPDATE:public:(trip_role(id) = ''owner''::text):'
  ]::text[],
  'trips has the exact accepted-member approved policy set'
);

select is(
  (
    select count(*)
    from pg_catalog.pg_policies
    where schemaname = 'public' and tablename = 'trip_invites'
  ),
  0::bigint,
  'trip invites has no direct client policy, including no ALL policy'
);

select ok(
  not exists (
    select 1
    from pg_catalog.pg_class relation
    join pg_catalog.pg_namespace namespace on namespace.oid = relation.relnamespace
    where namespace.nspname = 'public'
      and relation.relname in ('profiles', 'trips', 'trip_invites')
      and not relation.relrowsecurity
  ),
  'profile trip and invite authorization boundaries keep row level security enabled'
);

select ok(
  has_table_privilege('authenticated', 'public.profiles', 'SELECT')
    and has_table_privilege('authenticated', 'public.trips', 'SELECT')
    and not has_table_privilege('anon', 'public.profiles', 'SELECT')
    and not has_table_privilege('anon', 'public.trips', 'SELECT'),
  'profile and trip direct reads remain explicit authenticated client boundaries'
);

select ok(
  not has_table_privilege('authenticated', 'public.trip_invites', 'SELECT')
    and not has_table_privilege('authenticated', 'public.trip_invites', 'INSERT')
    and not has_table_privilege('authenticated', 'public.trip_invites', 'UPDATE')
    and not has_table_privilege('authenticated', 'public.trip_invites', 'DELETE')
    and not has_table_privilege('anon', 'public.trip_invites', 'SELECT')
    and not has_table_privilege('anon', 'public.trip_invites', 'INSERT')
    and not has_table_privilege('anon', 'public.trip_invites', 'UPDATE')
    and not has_table_privilege('anon', 'public.trip_invites', 'DELETE'),
  'anonymous and authenticated callers have no direct invite table privilege'
);

select ok(
  has_table_privilege('service_role', 'public.profiles', 'SELECT')
    and has_table_privilege('service_role', 'public.trips', 'SELECT')
    and has_table_privilege('service_role', 'public.trip_invites', 'SELECT')
    and has_table_privilege('service_role', 'public.trip_invites', 'INSERT')
    and has_table_privilege('service_role', 'public.trip_invites', 'UPDATE')
    and has_table_privilege('service_role', 'public.trip_invites', 'DELETE'),
  'service role retains the required table privileges'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_proc function
    where function.oid = to_regprocedure('public.list_trip_member_displays(uuid)')
      and function.prosecdef
      and function.provolatile = 'v'
      and function.proconfig = array['search_path=pg_catalog, public']::text[]
      and function.proowner = 'postgres'::regrole
  ),
  'display RPC is postgres-owned volatile security definer with a hardened search path'
);

select ok(
  coalesce(
    has_function_privilege(
      'authenticated',
      to_regprocedure('public.list_trip_member_displays(uuid)'),
      'EXECUTE'
    ),
    false
  )
    and coalesce(
      has_function_privilege(
        'service_role',
        to_regprocedure('public.list_trip_member_displays(uuid)'),
        'EXECUTE'
      ),
      false
    )
    and not coalesce(
      has_function_privilege(
        'anon',
        to_regprocedure('public.list_trip_member_displays(uuid)'),
        'EXECUTE'
      ),
      false
    )
    and not exists (
      select 1
      from pg_catalog.pg_proc function
      cross join lateral pg_catalog.aclexplode(
        coalesce(function.proacl, pg_catalog.acldefault('f', function.proowner))
      ) privilege
      where function.oid = to_regprocedure('public.list_trip_member_displays(uuid)')
        and privilege.grantee = 0
        and privilege.privilege_type = 'EXECUTE'
    ),
  'display RPC has authenticated and service-role execution without anon or public execution'
);

select is(
  (
    select coalesce(array_agg(output.name order by output.name), '{}'::text[])
    from pg_catalog.pg_proc function
    cross join lateral unnest(function.proargnames, function.proargmodes) as output(name, mode)
    where function.oid = to_regprocedure('public.list_trip_member_displays(uuid)')
      and output.mode = 't'
  ),
  array['avatar_url', 'id', 'name']::text[],
  'display RPC returns exactly id name and avatar_url, never email'
);

select ok(
  not exists (
    with recursive relation_dependents(relation_oid) as (
      select 'public.trip_invites'::regclass::oid
      union
      select rewrite.ev_class
      from relation_dependents depended_on
      join pg_catalog.pg_depend dependency
        on dependency.refobjid = depended_on.relation_oid
       and dependency.refclassid = 'pg_class'::regclass
      join pg_catalog.pg_rewrite rewrite
        on rewrite.oid = dependency.objid
       and dependency.classid = 'pg_rewrite'::regclass
      join pg_catalog.pg_class relation
        on relation.oid = rewrite.ev_class
       and relation.relkind in ('v', 'm')
    )
    select 1
    from relation_dependents dependent
    join pg_catalog.pg_class relation on relation.oid = dependent.relation_oid
    join pg_catalog.pg_namespace namespace on namespace.oid = relation.relnamespace
    where dependent.relation_oid <> 'public.trip_invites'::regclass::oid
      and namespace.nspname = 'public'
      and relation.relkind in ('v', 'm')
  ),
  'no public view or materialized view depends on trip invite rows'
);

select is(
  (
    select coalesce(
      array_agg(function.oid::regprocedure::text order by function.oid::regprocedure::text),
      '{}'::text[]
    )
    from pg_catalog.pg_proc function
    join pg_catalog.pg_namespace namespace on namespace.oid = function.pronamespace
    where namespace.nspname = 'public'
      and function.prokind = 'f'
      and function.prosrc ~* '\mtrip_invites\M'
      and (
        has_function_privilege('anon', function.oid, 'EXECUTE')
        or has_function_privilege('authenticated', function.oid, 'EXECUTE')
      )
  ),
  array[
    'accept_trip_invite(text)',
    'create_trip_invite(uuid,trip_role,text,timestamp with time zone,integer)',
    'preview_trip_invite(text)',
    'revoke_trip_invite(uuid,text)'
  ]::text[],
  'only token-scoped invite capability RPCs are client-executable'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_proc function
    where function.oid = to_regprocedure('public.accept_trip_invite(text)')
      and function.prosecdef
      and function.prorettype = 'uuid'::regtype
      and coalesce(
        has_function_privilege('authenticated', function.oid, 'EXECUTE'),
        false
      )
      and coalesce(
        has_function_privilege('service_role', function.oid, 'EXECUTE'), false)
      and not coalesce(has_function_privilege('anon', function.oid, 'EXECUTE'), false)
      and not exists (
        select 1
        from pg_catalog.aclexplode(
          coalesce(function.proacl, pg_catalog.acldefault('f', function.proowner))
        ) privilege
        where privilege.grantee = 0 and privilege.privilege_type = 'EXECUTE'
      )
  ),
  'sanctioned invite redemption is authenticated-only and returns only a trip UUID'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000002', true);

select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000002'),
  1,
  'accepted member directly reads only its own profile'
);
select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000001'),
  0,
  'accepted member cannot directly read an accepted co-member profile row or email'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  1,
  'accepted member directly reads its trip'
);
select is(
  pg_temp.visible_invite_count('40000000-0000-4000-8000-000000000101'),
  -1,
  'accepted member cannot directly select invite metadata'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  array[
    '40000000-0000-4000-8000-000000000001'::uuid,
    '40000000-0000-4000-8000-000000000002'::uuid
  ],
  'accepted member receives exactly accepted same-trip displays through the RPC'
);
select is(
  pg_temp.visible_expense_count('40000000-0000-4000-8000-000000000101'),
  1,
  'accepted member expense visibility remains available'
);

select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000006', true);

select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000006'),
  1,
  'outsider directly reads its own profile'
);
select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000001'),
  0,
  'outsider cannot directly read a foreign profile'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  0,
  'outsider cannot read a known trip UUID'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  '{}'::uuid[],
  'outsider receives an empty display RPC result'
);

select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000005', true);

select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000001'),
  0,
  'email-targeted invite-only actor cannot directly read a co-member profile'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  0,
  'email-targeted invite-only actor cannot read the invited trip before acceptance'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  '{}'::uuid[],
  'email-targeted invite-only actor receives no co-member displays'
);

select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000003', true);

select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000003'),
  1,
  'pending member actor directly reads its own profile'
);
select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000001'),
  0,
  'pending member actor cannot directly read an accepted profile'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  0,
  'pending member actor cannot read the trip'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  '{}'::uuid[],
  'pending member actor receives no displays'
);

select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000004', true);

select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000004'),
  1,
  'pending member subject directly reads its own profile'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  0,
  'pending member subject cannot read the trip'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  '{}'::uuid[],
  'pending member subject receives no displays'
);

select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000007', true);

select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000001'),
  0,
  'accepted member of a different trip cannot read a foreign profile'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  0,
  'accepted member of a different trip cannot read the first trip'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  '{}'::uuid[],
  'accepted member of a different trip receives no first-trip displays'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000102'),
  1,
  'accepted member of a different trip retains its own trip access'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000102'),
  array['40000000-0000-4000-8000-000000000007'::uuid],
  'accepted member of a different trip receives only its own trip displays'
);

reset role;
set local role anon;
select set_config('request.jwt.claim.sub', '', true);

select is(
  pg_temp.visible_profile_count('40000000-0000-4000-8000-000000000001'),
  -1,
  'anonymous actor has no direct profile SELECT privilege'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  -1,
  'anonymous actor has no direct trip SELECT privilege'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  null,
  'anonymous actor has no display RPC execution path'
);

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000001', true);

select is(pg_temp.invite_mutation_allowed('insert'), false, 'owner direct invite insert is denied pending Task 5 RPC issuance');
select is(pg_temp.invite_mutation_allowed('update'), false, 'owner direct invite update is denied pending Task 5 RPC mutation');
select is(pg_temp.invite_mutation_allowed('delete'), false, 'owner direct invite delete is denied pending Task 5 RPC mutation');

select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000005', true);

select is(
  public.accept_trip_invite('task4-valid-redemption-token'),
  '40000000-0000-4000-8000-000000000101'::uuid,
  'authenticated email-targeted redemption remains the sanctioned invite capability'
);
select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  1,
  'accepted invitee immediately receives trip visibility'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  array[
    '40000000-0000-4000-8000-000000000001'::uuid,
    '40000000-0000-4000-8000-000000000002'::uuid,
    '40000000-0000-4000-8000-000000000005'::uuid
  ],
  'accepted invitee immediately receives accepted displays without invite metadata'
);

reset role;
update public.trip_members
set status = 'accepted', joined_at = now()
where trip_id = '40000000-0000-4000-8000-000000000101'
  and user_id = '40000000-0000-4000-8000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000003', true);

select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  1,
  'accepted membership becomes visible immediately without a stale helper result'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  array[
    '40000000-0000-4000-8000-000000000001'::uuid,
    '40000000-0000-4000-8000-000000000002'::uuid,
    '40000000-0000-4000-8000-000000000003'::uuid,
    '40000000-0000-4000-8000-000000000005'::uuid
  ],
  'display RPC becomes visible immediately after pending acceptance'
);

reset role;
update public.trip_members
set status = 'pending', joined_at = null
where trip_id = '40000000-0000-4000-8000-000000000101'
  and user_id = '40000000-0000-4000-8000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub', '40000000-0000-4000-8000-000000000003', true);

select is(
  pg_temp.visible_trip_count('40000000-0000-4000-8000-000000000101'),
  0,
  'pending revocation becomes visible immediately without a stale helper result'
);
select is(
  pg_temp.visible_member_display_ids('40000000-0000-4000-8000-000000000101'),
  '{}'::uuid[],
  'display RPC is immediately empty after pending revocation'
);

reset role;
set local role service_role;

select ok(
  pg_temp.visible_profile_total() >= 7,
  'service role continues to bypass client row visibility for administrative work'
);

select * from finish();
rollback;
