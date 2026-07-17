begin;

select plan(2);

create or replace function pg_temp.authorization_function_definitions()
returns table (identity text, definition text)
language sql stable as $$
  select
    pg_catalog.pg_get_function_identity_arguments(function.oid),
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

select ok(
  not exists (
    select 1 from pg_temp.authorization_function_definitions() target
    where target.definition ~ $pattern$pg_trigger_depth\s*\($pattern$
  ),
  'receipt authorization does not trust generic trigger nesting depth'
);

select * from finish();
rollback;
