begin;

select plan(3);

create or replace function pg_temp.authorization_function_definitions()
returns table (identity oid, definition text)
language sql stable as $$
  select
    function.oid,
    lower(pg_catalog.pg_get_functiondef(function.oid))
  from pg_catalog.pg_proc function
  join pg_catalog.pg_namespace namespace on namespace.oid = function.pronamespace
  where function.prokind = 'f'
    and (
      namespace.nspname = 'private'
      or (
        namespace.nspname = 'public'
        and function.proname in (
          'set_expense_visibility',
          'update_deposit_request_status',
          'request_trip_deletion',
          'claim_trip_deletion',
          'read_trip_deletion_status',
          'write_trip_deletion_status',
          'request_account_erasure_service',
          'write_account_erasure_status',
          'drain_account_erasure_queues',
          'account_erasure_queue_residue',
          'account_owned_storage_paths',
          'reconcile_account_erasure_expenses',
          'account_erasure_completed_by_capability',
          'create_expense_with_participants'
        )
      )
    );
$$;

select ok(
  not exists (
    select 1 from pg_temp.authorization_function_definitions() target
    where target.definition ~
      $pattern$(current_setting|set_config)\s*\(\s*'app\.$pattern$
  ),
  'authorization functions do not trust client-settable app session state'
);

-- The creator FK may clear historical attribution when a profile disappears.
-- It is the only non-receipt use of depth; check its exact scope below.
select is(
  (select array_agg(target.identity) from pg_temp.authorization_function_definitions() target
   where target.definition ~ $pattern$pg_trigger_depth\s*\($pattern$),
  array['private.guard_trip_creator_attribution()'::regprocedure::oid],
  'only the trip creator attribution guard checks trigger depth'
);

select ok(exists (
  select from pg_catalog.pg_proc p
  join pg_catalog.pg_trigger t on t.tgfoid = p.oid
  where p.oid = 'private.guard_trip_creator_attribution()'::regprocedure
    and p.prosecdef and p.proowner = 'postgres'::regrole
    and p.proconfig = array['search_path=pg_catalog']
    and t.tgrelid = 'public.trips'::regclass and t.tgtype = 19 and t.tgenabled = 'O'
    and not exists (select from pg_catalog.pg_trigger other
                    where other.tgfoid = p.oid and other.oid <> t.oid)
    and trim(regexp_replace(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'), '\s+', ' ', 'g')) =
      'begin if new.created_by is not distinct from old.created_by then return new; end if; '
      'if new.created_by is null and pg_catalog.pg_trigger_depth() > 1 then return new; end if; '
      'raise exception ''trip_creator_attribution_immutable''; end;'
    and exists (select from pg_catalog.pg_constraint c
                where c.conrelid = t.tgrelid and c.confrelid = 'public.profiles'::regclass
                  and c.conname = 'trips_created_by_fkey' and c.confdeltype = 'n')
), 'the only exception allows a nested null but never reassignment');

select * from finish();
rollback;
