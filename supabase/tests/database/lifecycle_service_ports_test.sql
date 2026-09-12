begin;

create or replace function pg_temp.has_locked_search_path(target oid)
returns boolean language sql stable as $$
  select coalesce(
    function.prosecdef
      and paths.settings = array['search_path=pg_catalog, public']::text[],
    false
  )
  from pg_catalog.pg_proc function
  cross join lateral (
    select array_agg(setting order by setting) as settings
    from unnest(coalesce(function.proconfig, array[]::text[])) setting
    where setting like 'search_path=%'
  ) paths
  where function.oid = target;
$$;

create or replace function pg_temp.lifecycle_service_ports()
returns table (oid oid)
language sql stable as $$
  select unnest(array[
    to_regprocedure('public.read_trip_deletion_status(uuid,uuid,uuid,text)')::oid,
    to_regprocedure('public.write_trip_deletion_status(uuid,text)')::oid,
    to_regprocedure('public.request_account_erasure_service(uuid)')::oid,
    to_regprocedure('public.request_account_erasure_service(uuid,text)')::oid,
    to_regprocedure('public.write_account_erasure_status(uuid,text)')::oid,
    to_regprocedure('public.drain_account_erasure_queues(uuid,uuid[])')::oid,
    to_regprocedure('public.account_erasure_queue_residue(uuid,uuid[])')::oid,
    to_regprocedure('public.account_owned_storage_paths(uuid)')::oid,
    to_regprocedure('public.reconcile_account_erasure_expenses(uuid)')::oid,
    to_regprocedure('public.account_erasure_completed_by_capability(text)')::oid
  ]);
$$;

select plan(5);

select ok(
  (select count(*) from pg_temp.lifecycle_service_ports()) = 10
    and not exists (
      select 1
      from pg_temp.lifecycle_service_ports() port
      where not pg_temp.has_locked_search_path(port.oid)
    ),
  'all lifecycle service ports exist as locked-path security definers'
);

select ok(
  not exists (
    select 1
    from pg_temp.lifecycle_service_ports() port
    where not coalesce(
      has_function_privilege('service_role', port.oid, 'EXECUTE'), false
    )
      or coalesce(has_function_privilege('authenticated', port.oid, 'EXECUTE'), false)
      or coalesce(has_function_privilege('anon', port.oid, 'EXECUTE'), false)
  ),
  'lifecycle service ports grant execute only to service_role'
);

select ok(
  pg_get_functiondef(
    to_regprocedure('public.read_trip_deletion_status(uuid,uuid,uuid,text)')
  ) ~ 'private\.trip_deletion_jobs'
    and pg_get_functiondef(
      to_regprocedure('public.account_owned_storage_paths(uuid)')
    ) ~ 'storage\.objects'
    and pg_get_functiondef(
      to_regprocedure('public.account_owned_storage_paths(uuid)')
    ) ~ 'p_subject_id::text'
    and pg_get_functiondef(
      to_regprocedure('public.reconcile_account_erasure_expenses(uuid)')
    ) ~ 'public\.expenses'
    and pg_get_functiondef(
      to_regprocedure('public.account_erasure_completed_by_capability(text)')
    ) ~ 'private\.account_erasure_jobs'
    and pg_get_functiondef(
      to_regprocedure('public.drain_account_erasure_queues(uuid,uuid[])')
    ) !~ 'private\.account_erasure_jobs'
    and pg_get_functiondef(
      to_regprocedure('public.drain_account_erasure_queues(uuid,uuid[])')
    ) ~ 'public\.personal_visit_journeys'
    and pg_get_functiondef(
      to_regprocedure('public.account_erasure_queue_residue(uuid,uuid[])')
    ) ~ 'public\.personal_visit_journeys'
    and pg_get_functiondef(
      to_regprocedure('public.account_erasure_queue_residue(uuid,uuid[])')
    ) ~ 'public\.personal_visit_destinations',
  'ports preserve terminal retry state while reconciling only required lifecycle data'
);

select ok(
  exists (
    select 1 from supabase_migrations.schema_migrations
    where version = '202607170001'
  )
    and exists (
      select 1 from supabase_migrations.schema_migrations
      where version = '202607170002'
    )
    and exists (
      select 1 from supabase_migrations.schema_migrations
    where version = '202607170003'
    ) and exists (
      select 1 from supabase_migrations.schema_migrations
      where version = '202607170004'
    ) and exists (
      select 1 from supabase_migrations.schema_migrations
      where version = '202607170005'
    ) and exists (
      select 1 from supabase_migrations.schema_migrations
      where version = '202607170006'
    ) and exists (
      select 1 from supabase_migrations.schema_migrations
      where version = '202607170007'
    ) and exists (
      select 1 from supabase_migrations.schema_migrations
      where version = '202607170008'
    ),
  'append-only lifecycle migrations are present in the local ledger'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_proc function
    where function.oid = to_regprocedure('public.claim_trip_deletion(uuid,text)')
      and function.prosecdef
      and pg_temp.has_locked_search_path(function.oid)
      and coalesce(has_function_privilege('authenticated', function.oid, 'EXECUTE'), false)
      and not coalesce(has_function_privilege('anon', function.oid, 'EXECUTE'), false)
      and pg_get_functiondef(function.oid) ~ 'for update'
  ),
  'trip deletion claims are authenticated, locked, and serialized'
);

select * from finish();
rollback;
