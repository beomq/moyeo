begin;

create temp table expense_visibility_probe
(like public.expenses including defaults including constraints including generated);

create or replace function pg_temp.try_expense_visibility(candidate text)
returns boolean language plpgsql as $$
begin
  if not exists (
    select 1 from pg_catalog.pg_attribute
    where attrelid = to_regclass('pg_temp.expense_visibility_probe')
      and attname = 'visibility' and not attisdropped
  ) then
    return false;
  end if;
  truncate expense_visibility_probe;
  execute $sql$
    insert into expense_visibility_probe (
      id, trip_id, title, total_amount, currency, fx_rate, paid_by,
      split_type, expense_date, created_by, visibility
    ) values (
      gen_random_uuid(), gen_random_uuid(), 'probe', 1, 'KRW', 1,
      gen_random_uuid(), 'equal', date '2026-01-01', gen_random_uuid(), $1
    )
  $sql$ using candidate;
  return true;
exception when others then
  return false;
end;
$$;

create or replace function pg_temp.classify_expense(payload jsonb)
returns jsonb language plpgsql as $$
declare
  result jsonb;
begin
  if to_regprocedure('private.classify_expense_visibility(jsonb)') is null then
    return null;
  end if;
  execute 'select private.classify_expense_visibility($1)' into result using payload;
  return result;
exception when others then
  return null;
end;
$$;

create or replace function pg_temp.has_safe_search_path(target oid)
returns boolean language sql stable as $$
  select coalesce(
    function.prosecdef
      and paths.settings in (
        array['search_path=public']::text[],
        array['search_path=pg_catalog, public']::text[]
      ),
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

create or replace function pg_temp.has_safe_invoker_search_path(target oid)
returns boolean language sql stable as $$
  select coalesce(
    not function.prosecdef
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

create or replace function pg_temp.policy_semantic_text(qual text, with_check text)
returns text language sql stable as $$
  with expression as (
    select coalesce(qual, '') || ' ' || coalesce(with_check, '') as body
  )
  select expression.body || ' ' || coalesce(string_agg(pg_get_functiondef(function.oid), ' '), '')
  from expression
  left join pg_catalog.pg_proc function
    on position(function.proname in expression.body) > 0
  group by expression.body;
$$;

create temp table idempotent_replay_probe (
  first_processed integer,
  second_processed integer,
  expenses_before bigint,
  expenses_after_first bigint,
  expenses_after_second bigint,
  audit_before bigint,
  audit_after_first bigint,
  audit_after_second bigint,
  review_before bigint,
  review_after_first bigint,
  review_after_second bigint
);

create or replace function pg_temp.run_idempotent_replay_probe()
returns boolean language plpgsql as $$
declare
  first_processed integer;
  second_processed integer;
  expenses_before bigint;
  expenses_after_first bigint;
  expenses_after_second bigint;
  audit_before bigint;
  audit_after_first bigint;
  audit_after_second bigint;
  review_before bigint;
  review_after_first bigint;
  review_after_second bigint;
  absent_ids uuid[] := array[
    '70000000-0000-4000-8000-00000000fff1'::uuid,
    '70000000-0000-4000-8000-00000000fff2'::uuid
  ];
begin
  if to_regprocedure('private.backfill_expense_privacy(uuid[])') is null
    or to_regclass('private.expense_privacy_audit') is null
    or to_regclass('private.expense_privacy_review') is null
  then
    return false;
  end if;

  truncate idempotent_replay_probe;
  select count(*) into expenses_before from public.expenses;
  execute 'select count(*) from private.expense_privacy_audit' into audit_before;
  execute 'select count(*) from private.expense_privacy_review' into review_before;

  execute 'select private.backfill_expense_privacy($1)'
    into first_processed using absent_ids;
  select count(*) into expenses_after_first from public.expenses;
  execute 'select count(*) from private.expense_privacy_audit' into audit_after_first;
  execute 'select count(*) from private.expense_privacy_review' into review_after_first;

  execute 'select private.backfill_expense_privacy($1)'
    into second_processed using absent_ids;
  select count(*) into expenses_after_second from public.expenses;
  execute 'select count(*) from private.expense_privacy_audit' into audit_after_second;
  execute 'select count(*) from private.expense_privacy_review' into review_after_second;

  insert into idempotent_replay_probe values (
    first_processed,
    second_processed,
    expenses_before,
    expenses_after_first,
    expenses_after_second,
    audit_before,
    audit_after_first,
    audit_after_second,
    review_before,
    review_after_first,
    review_after_second
  );
  return true;
exception when others then
  return false;
end;
$$;

create or replace function pg_temp.backfill_ledger_recorded()
returns boolean language plpgsql stable as $$
declare
  recorded boolean;
begin
  if to_regclass('private.expense_privacy_backfill_runs') is null then
    return false;
  end if;
  execute $query$
    select exists (
      select 1 from private.expense_privacy_backfill_runs run
      where run.migration_version = '202607140001'
        and run.completed_at is not null
    )
  $query$ into recorded;
  return recorded;
exception when others then
  return false;
end;
$$;

select plan(57);

select ok(
  pg_temp.try_expense_visibility('trip')
    and pg_temp.try_expense_visibility('private')
    and not pg_temp.try_expense_visibility('hidden')
    and not pg_temp.try_expense_visibility(null),
  'visibility constraint accepts only trip and private'
);

select ok(
  to_regnamespace('private') is not null
    and to_regclass('private.expense_privacy_audit') is not null
    and to_regclass('private.expense_privacy_review') is not null
    and to_regclass('private.expense_privacy_backfill_runs') is not null
    and to_regclass('private.trip_deletion_jobs') is not null
    and to_regclass('private.account_erasure_jobs') is not null,
  'private audit review deletion and erasure catalogs exist'
);

select ok(
  to_regnamespace('private') is not null
    and not has_schema_privilege('anon', 'private', 'USAGE')
    and not has_schema_privilege('authenticated', 'private', 'USAGE')
    and not exists (
      select 1 from information_schema.role_table_grants
      where table_schema = 'private' and grantee in ('PUBLIC', 'anon', 'authenticated')
    ),
  'private security catalogs revoke client schema and table access'
);

select ok(
  (
    select array_agg(column_name::text order by ordinal_position)
    from information_schema.columns
    where table_schema = 'private' and table_name = 'expense_privacy_audit'
  ) = array['id', 'expense_id', 'trip_id', 'reason_code', 'classified_visibility', 'created_at'],
  'privacy audit stores only identifiers deterministic reason and classification'
);

select ok(
  (
    select array_agg(column_name::text order by ordinal_position)
    from information_schema.columns
    where table_schema = 'private' and table_name = 'expense_privacy_review'
  ) = array['id', 'expense_id', 'trip_id', 'reason_code', 'classified_visibility', 'created_at'],
  'privacy review stores only identifiers deterministic reason and classification'
);

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000001',
    'usage_type', 'individual',
    'memo', '{"usageType":"private","paymentType":"private","isDeposit":false,"isRequest":false}',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )),
  '{"reason":"explicit_mobile_private","visibility":"private"}'::jsonb,
  'classifier makes only consistent explicit mobile markers private'
);

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000001',
    'usage_type', 'individual', 'memo', '{}',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )),
  '{"reason":"web_individual_trip_visible","visibility":"trip"}'::jsonb,
  'classifier keeps web individual trip-visible'
);

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000002',
    'usage_type', 'individual',
    'memo', '{"usageType":"private","payerType":"shared"}',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )),
  '{"reason":"private_marker_conflict","visibility":"trip"}'::jsonb,
  'classifier keeps conflicting private markers trip-visible'
);

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000001',
    'usage_type', 'individual', 'memo', '{',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )),
  '{"reason":"malformed_memo","visibility":"trip"}'::jsonb,
  'classifier keeps malformed legacy memo trip-visible'
);

select is(
  pg_temp.classify_expense(jsonb_build_object(
    'created_by', '10000000-0000-0000-0000-000000000001',
    'paid_by', '10000000-0000-0000-0000-000000000001',
    'usage_type', 'private', 'memo', '{"legacy":"unknown"}',
    'participant_count', 0, 'item_count', 0, 'receipt_consistent', true
  )),
  '{"reason":"ambiguous_legacy","visibility":"trip"}'::jsonb,
  'classifier keeps ambiguous legacy data trip-visible'
);

select ok(
  pg_temp.classify_expense(jsonb_build_object('memo', '{')) is not null
    and pg_temp.classify_expense(jsonb_build_object('memo', '{'))
      is not distinct from pg_temp.classify_expense(jsonb_build_object('memo', '{')),
  'classifier output is deterministic for identical input'
);

select ok(
  pg_temp.run_idempotent_replay_probe(),
  'post-migration backfill replay executes without a privileged fixture bypass'
);

select is(
  (select first_processed from idempotent_replay_probe),
  0,
  'first replay over absent identifiers processes no rows'
);

select is(
  (select second_processed from idempotent_replay_probe),
  0,
  'repeated replay over absent identifiers remains a no-op'
);

select is(
  (select expenses_after_first from idempotent_replay_probe),
  (select expenses_before from idempotent_replay_probe),
  'first no-op replay preserves the expense catalog'
);

select is(
  (select expenses_after_second from idempotent_replay_probe),
  (select expenses_before from idempotent_replay_probe),
  'repeated no-op replay preserves the expense catalog'
);

select is(
  (select audit_after_first from idempotent_replay_probe),
  (select audit_before from idempotent_replay_probe),
  'first no-op replay preserves the redacted audit catalog'
);

select is(
  (select audit_after_second from idempotent_replay_probe),
  (select audit_before from idempotent_replay_probe),
  'repeated no-op replay preserves the redacted audit catalog'
);

select is(
  (select review_after_first from idempotent_replay_probe),
  (select review_before from idempotent_replay_probe),
  'first no-op replay preserves the manual review catalog'
);

select is(
  (select review_after_second from idempotent_replay_probe),
  (select review_before from idempotent_replay_probe),
  'repeated no-op replay preserves the manual review catalog'
);

select ok(
  to_regprocedure('private.backfill_expense_privacy(uuid[])') is not null
    and pg_temp.has_safe_search_path(to_regprocedure('private.backfill_expense_privacy(uuid[])'))
    and to_regprocedure('private.classify_expense_visibility(jsonb)') is not null
    and pg_temp.has_safe_search_path(
      to_regprocedure('private.classify_expense_visibility(jsonb)')
    )
    and coalesce(
      has_function_privilege(
        'service_role', to_regprocedure('private.backfill_expense_privacy(uuid[])'), 'EXECUTE'
      ),
      false
    )
    and not coalesce(
      has_function_privilege(
        'authenticated', to_regprocedure('private.backfill_expense_privacy(uuid[])'), 'EXECUTE'
      ),
      false
    )
    and not coalesce(
      has_function_privilege(
        'anon', to_regprocedure('private.backfill_expense_privacy(uuid[])'), 'EXECUTE'
      ),
      false
    ),
  'classifier and backfill replay seam are locked-path and backfill is service-role-only'
);

select ok(
  pg_temp.backfill_ledger_recorded(),
  'production backfill completion is recorded in the private migration ledger'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_trigger trigger
    join pg_catalog.pg_proc function on function.oid = trigger.tgfoid
    join pg_catalog.pg_namespace namespace on namespace.oid = function.pronamespace
    where trigger.tgrelid = 'public.expenses'::regclass
      and not trigger.tgisinternal and trigger.tgenabled <> 'D'
      and trigger.tgtype & 1 = 1 and trigger.tgtype & 2 = 2
      and trigger.tgtype & 4 = 4 and trigger.tgtype & 16 = 16
      and namespace.nspname = 'private' and function.prosecdef
      and pg_temp.has_safe_search_path(function.oid)
  ),
  'expense insert-update bridge is a locked-path before-row security trigger'
);

select ok(
  exists (
    select 1
    from pg_catalog.pg_trigger trigger
    join pg_catalog.pg_proc function on function.oid = trigger.tgfoid
    join pg_catalog.pg_namespace namespace on namespace.oid = function.pronamespace
    where trigger.tgrelid = 'public.receipts'::regclass
      and not trigger.tgisinternal and trigger.tgenabled <> 'D'
      and trigger.tgtype & 1 = 1 and trigger.tgtype & 2 = 2
      and trigger.tgtype & 4 = 4 and trigger.tgtype & 16 = 16
      and namespace.nspname = 'private' and function.prosecdef
      and pg_temp.has_safe_search_path(function.oid)
  ),
  'receipt insert-update canonicalization is a before-row security trigger'
);

select ok(
  (
    select count(distinct trigger.tgrelid)
    from pg_catalog.pg_trigger trigger
    join pg_catalog.pg_proc function on function.oid = trigger.tgfoid
    join pg_catalog.pg_namespace namespace on namespace.oid = function.pronamespace
    where trigger.tgrelid in (
      'public.expense_participants'::regclass,
      'public.expense_items'::regclass,
      'public.expense_item_members'::regclass
    )
      and not trigger.tgisinternal and trigger.tgenabled <> 'D'
      and trigger.tgtype & 1 = 1 and trigger.tgtype & 2 = 2 and trigger.tgtype & 16 = 16
      and namespace.nspname = 'private' and function.prosecdef
      and pg_temp.has_safe_search_path(function.oid)
  ) = 3,
  'every child relation has a before-update immutable-parent security trigger'
);

select ok(
  not has_table_privilege('anon', 'public.expenses', 'UPDATE')
    and not has_table_privilege('authenticated', 'public.expenses', 'UPDATE'),
  'clients have no table-wide expense update grant'
);

select ok(
  not has_any_column_privilege('anon', 'public.expenses', 'UPDATE'),
  'anon has no expense column update grant'
);

select ok(
  (
    select array_agg(column_name order by column_name)
    from information_schema.column_privileges
    where table_schema = 'public' and table_name = 'expenses'
      and grantee = 'authenticated' and privilege_type = 'UPDATE'
  ) = array[
    'currency', 'expense_date', 'fx_rate', 'memo', 'paid_by', 'place_id',
    'receipt_id', 'schedule_id', 'settlement_status', 'split_type', 'title',
    'total_amount', 'updated_at', 'usage_type'
  ]::information_schema.sql_identifier[],
  'authenticated update grant is the exact safe-column allowlist'
);

select ok(
  not has_column_privilege('authenticated', 'public.expenses', 'created_by', 'UPDATE')
    and not has_column_privilege('authenticated', 'public.expenses', 'trip_id', 'UPDATE')
    and not has_column_privilege('authenticated', 'public.expenses', 'visibility', 'UPDATE'),
  'canonical creator trip and visibility columns have no direct update grant'
);

select ok(
  not exists (
    select 1
    from unnest(array['expenses', 'expense_participants', 'expense_items', 'expense_item_members', 'receipts']) table_name
    where (
      select count(*) from pg_catalog.pg_policies policy
      where policy.schemaname = 'public' and policy.tablename = table_name
        and policy.cmd in ('SELECT', 'INSERT', 'UPDATE', 'DELETE')
        and policy.roles = array['authenticated']::name[]
        and policy.permissive = 'PERMISSIVE'
        and case policy.cmd
          when 'SELECT' then policy.qual is not null and policy.with_check is null
          when 'INSERT' then policy.qual is null and policy.with_check is not null
          when 'UPDATE' then policy.qual is not null and policy.with_check is not null
          when 'DELETE' then policy.qual is not null and policy.with_check is null
          else false
        end
    ) <> 4
  ),
  'parent child and receipt tables have exactly four authenticated command policies'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_policies
    where schemaname = 'public' and tablename = 'expenses' and cmd = 'SELECT'
      and qual <> 'true'
      and pg_temp.policy_semantic_text(qual, with_check)
        ~ '(is_trip_member|trip_role|trip_members)'
      and pg_temp.policy_semantic_text(qual, with_check) ~ 'visibility'
      and pg_temp.policy_semantic_text(qual, with_check) ~ 'created_by'
      and pg_temp.policy_semantic_text(qual, with_check) ~ 'auth\.uid'
  ),
  'expense select policy semantically requires membership visibility and creator identity'
);

select ok(
  (
    select count(*) from pg_catalog.pg_policies
    where schemaname = 'public' and tablename = 'expenses'
      and cmd in ('INSERT', 'UPDATE', 'DELETE')
      and roles = array['authenticated']::name[]
      and (coalesce(qual, '') || coalesce(with_check, '')) <> 'true'
      and pg_temp.policy_semantic_text(qual, with_check)
        ~ '(is_trip_member|trip_role|trip_members)'
      and pg_temp.policy_semantic_text(qual, with_check) ~ 'created_by'
      and pg_temp.policy_semantic_text(qual, with_check) ~ 'auth\.uid'
  ) = 3,
  'expense write policies semantically require membership and creator access'
);

select ok(
  not exists (
    select 1 from pg_catalog.pg_policies
    where schemaname = 'public'
      and tablename in ('expense_participants', 'expense_items', 'expense_item_members', 'receipts')
      and roles && array['public','anon','authenticated']::name[]
      and cmd in ('SELECT', 'INSERT', 'UPDATE', 'DELETE')
      and (
        (coalesce(qual, '') || coalesce(with_check, '')) !~ '(expense|receipt.*access)'
        or (coalesce(qual, '') || coalesce(with_check, ''))
          !~ '(is_trip_member|trip_role|member|expense|receipt.*access)'
      )
  )
    and (
      select count(*) from pg_catalog.pg_policies
      where schemaname = 'public'
        and tablename in ('expense_participants', 'expense_items', 'expense_item_members', 'receipts')
        and roles && array['public','anon','authenticated']::name[]
    ) = 16,
  'child and receipt policies require membership-derived canonical parent access'
);

select ok(
  not exists (
    select 1 from pg_catalog.pg_policies
    where schemaname = 'public'
      and policyname in (
        'expenses_read', 'expenses_insert_editor', 'expenses_update_editor_owner', 'expenses_delete_editor_owner',
        'expense_participants_read', 'expense_participants_write_editor',
        'expense_items_read', 'expense_items_write_editor',
        'expense_item_members_read', 'expense_item_members_write_editor',
        'receipts_read', 'receipts_insert_editor', 'receipts_update_editor_owner', 'receipts_delete_editor_owner'
      )
  ),
  'legacy broad relational policies are absent'
);

select ok(
  (
    select count(distinct cmd) from pg_catalog.pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and roles = array['authenticated']::name[]
      and cmd in ('SELECT', 'INSERT', 'UPDATE', 'DELETE')
      and coalesce(qual, with_check, '') ~ '(bucket_id|foldername)'
      and case cmd
        when 'SELECT' then qual is not null and with_check is null
        when 'INSERT' then qual is null and with_check is not null
        when 'UPDATE' then qual is not null and with_check is not null
        when 'DELETE' then qual is not null and with_check is null
        else false
      end
  ) = 4
    and exists (
      select 1 from pg_catalog.pg_policies
      where schemaname = 'storage' and tablename = 'objects'
        and coalesce(qual, with_check, '') ~ 'receipts'
    ),
  'storage policies are command-specific path-aware and receipt-aware'
);

select ok(
  not exists (
    select 1 from pg_catalog.pg_policies
    where schemaname = 'storage' and tablename = 'objects'
      and policyname in ('trip_storage_member_read', 'trip_storage_editor_write')
  ),
  'legacy broad trip storage policies are absent'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_index index
    where index.indrelid = 'public.expenses'::regclass and index.indpred is null
      and (
        select array_agg(attribute.attname::text order by key.ordinality)
        from unnest(index.indkey) with ordinality key(attnum, ordinality)
        join pg_catalog.pg_attribute attribute
          on attribute.attrelid = index.indrelid and attribute.attnum = key.attnum
        where key.ordinality <= index.indnkeyatts
      ) = array['trip_id', 'visibility', 'created_by']
  ),
  'expense access index covers trip visibility creator without a partial predicate'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_index index
    join pg_catalog.pg_attribute attribute
      on attribute.attrelid = index.indrelid and attribute.attnum = index.indkey[0]
    where index.indrelid = 'public.expense_participants'::regclass
      and attribute.attname = 'expense_id' and index.indpred is null
  ),
  'participant access index leads with expense_id and has no partial predicate'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_index index
    join pg_catalog.pg_attribute attribute
      on attribute.attrelid = index.indrelid and attribute.attnum = index.indkey[0]
    where index.indrelid = 'public.expense_items'::regclass
      and attribute.attname = 'expense_id' and index.indpred is null
  ),
  'item access index leads with expense_id and has no partial predicate'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_index index
    join pg_catalog.pg_attribute attribute
      on attribute.attrelid = index.indrelid and attribute.attnum = index.indkey[0]
    where index.indrelid = 'public.expense_item_members'::regclass
      and attribute.attname = 'expense_item_id' and index.indpred is null
  ),
  'item-member access index leads with expense_item_id and has no partial predicate'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_index index
    join pg_catalog.pg_attribute attribute
      on attribute.attrelid = index.indrelid and attribute.attnum = index.indkey[0]
    where index.indrelid = 'public.receipts'::regclass and attribute.attname = 'expense_id'
      and pg_get_expr(index.indpred, index.indrelid) ~ 'expense_id IS NOT NULL'
  ),
  'receipt access index leads with expense_id and excludes unlinked drafts'
);

select ok(
  to_regclass('private.trip_deletion_jobs') is not null
    and exists (
      select 1 from pg_catalog.pg_index index
      where index.indrelid = to_regclass('private.trip_deletion_jobs') and index.indisunique
        and index.indpred is null
        and (
          select array_agg(attribute.attname::text order by key.ordinality)
          from unnest(index.indkey) with ordinality key(attnum, ordinality)
          join pg_catalog.pg_attribute attribute
            on attribute.attrelid = index.indrelid and attribute.attnum = key.attnum
          where key.ordinality <= index.indnkeyatts
        ) = array['trip_id', 'requested_by', 'idempotency_key']
    ),
  'deletion jobs have an unpredicated three-key idempotency index'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_proc function
    where function.oid = to_regprocedure('public.set_expense_visibility(uuid,text)')
      and function.prosecdef
      and pg_temp.has_safe_search_path(function.oid)
      and pg_get_functiondef(function.oid) ~* 'for[[:space:]]+update'
      and pg_get_functiondef(function.oid) ~ 'auth\.uid'
  ),
  'visibility RPC authenticates creator and locks the parent row'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_trigger trigger
    join pg_catalog.pg_proc function on function.oid = trigger.tgfoid
    where trigger.tgrelid in ('public.expense_participants'::regclass, 'public.expense_items'::regclass)
      and pg_get_functiondef(function.oid) ~* 'for[[:space:]]+(key[[:space:]]+share|update)'
      and pg_temp.has_safe_search_path(function.oid)
  ),
  'child guards acquire a parent row lock compatible with visibility serialization'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_proc function
    where function.oid = to_regprocedure('public.update_deposit_request_status(uuid,text)')
      and function.prosecdef and pg_get_functiondef(function.oid) ~ 'auth\.uid'
      and pg_temp.has_safe_search_path(function.oid)
      and pg_get_functiondef(function.oid) ~ 'requestStatus'
  ),
  'deposit RPC authenticates actor and updates only request status'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_proc function
    where function.oid = to_regprocedure('public.request_trip_deletion(uuid,text)')
      and function.prosecdef and pg_get_functiondef(function.oid) ~ '(trip_role|owner)'
      and pg_temp.has_safe_search_path(function.oid)
      and pg_get_functiondef(function.oid) ~ 'idempotency'
  ),
  'trip deletion RPC enforces owner role and idempotency'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_proc function
    join pg_catalog.pg_namespace namespace on namespace.oid = function.pronamespace
    where namespace.nspname = 'private' and function.proname = 'request_account_erasure'
      and function.prosecdef
      and pg_temp.has_safe_search_path(function.oid)
  ),
  'account erasure support remains private and security-definer'
);

select ok(
  coalesce(has_function_privilege('authenticated', to_regprocedure('public.set_expense_visibility(uuid,text)'), 'EXECUTE'), false)
    and not coalesce(has_function_privilege('anon', to_regprocedure('public.set_expense_visibility(uuid,text)'), 'EXECUTE'), false),
  'visibility RPC execute grant is authenticated-only'
);

select ok(
  coalesce(has_function_privilege('authenticated', to_regprocedure('public.update_deposit_request_status(uuid,text)'), 'EXECUTE'), false)
    and not coalesce(has_function_privilege('anon', to_regprocedure('public.update_deposit_request_status(uuid,text)'), 'EXECUTE'), false),
  'deposit RPC execute grant is authenticated-only'
);

select ok(
  coalesce(has_function_privilege('authenticated', to_regprocedure('public.request_trip_deletion(uuid,text)'), 'EXECUTE'), false)
    and not coalesce(has_function_privilege('anon', to_regprocedure('public.request_trip_deletion(uuid,text)'), 'EXECUTE'), false),
  'trip deletion RPC execute grant is authenticated-only'
);

select ok(
  coalesce(has_function_privilege('service_role', to_regprocedure('private.request_account_erasure(uuid)'), 'EXECUTE'), false)
    and not coalesce(has_function_privilege('authenticated', to_regprocedure('private.request_account_erasure(uuid)'), 'EXECUTE'), false)
    and not coalesce(has_function_privilege('anon', to_regprocedure('private.request_account_erasure(uuid)'), 'EXECUTE'), false),
  'account erasure execute grant is service-role-only'
);

select ok(
  exists (select 1 from supabase_migrations.schema_migrations where version = '202607140001'),
  'canonical privacy migration is present in the local ledger'
);

select ok(
  to_regprocedure(
    'public.create_expense_with_participants(uuid,uuid,text,numeric,text,numeric,uuid,date,text,text,jsonb)'
  ) is not null,
  'atomic expense create RPC has the exact public signature'
);

select ok(
  pg_temp.has_safe_invoker_search_path(
    to_regprocedure(
      'public.create_expense_with_participants(uuid,uuid,text,numeric,text,numeric,uuid,date,text,text,jsonb)'
    )
  ),
  'atomic expense create RPC is SECURITY INVOKER with a fixed safe search path'
);

select ok(
  exists (
    select 1 from pg_catalog.pg_proc function
    where function.oid = to_regprocedure(
      'public.create_expense_with_participants(uuid,uuid,text,numeric,text,numeric,uuid,date,text,text,jsonb)'
    )
      and pg_get_functiondef(function.oid) ~ 'auth\.uid'
      and pg_get_functiondef(function.oid) ~ 'expense_participants'
      and pg_get_functiondef(function.oid) ~ 'visibility'
      and (
        select count(*)
        from pg_catalog.pg_trigger trigger
        join pg_catalog.pg_proc lock_function on lock_function.oid = trigger.tgfoid
        where trigger.tgname in (
          'expense_z_create_membership_guard',
          'expense_participant_member_guard'
        )
          and not trigger.tgisinternal
          and lock_function.prosecdef
          and pg_temp.has_safe_search_path(lock_function.oid)
          and pg_get_functiondef(lock_function.oid)
            ~* 'for[[:space:]]+key[[:space:]]+share'
      ) = 2
  ),
  'atomic expense create RPC authenticates and owns parent-plus-child persistence with locked member guards'
);

select ok(
  coalesce(
    has_function_privilege(
      'authenticated',
      to_regprocedure(
        'public.create_expense_with_participants(uuid,uuid,text,numeric,text,numeric,uuid,date,text,text,jsonb)'
      ),
      'EXECUTE'
    ),
    false
  )
    and not coalesce(
      has_function_privilege(
        'anon',
        to_regprocedure(
          'public.create_expense_with_participants(uuid,uuid,text,numeric,text,numeric,uuid,date,text,text,jsonb)'
        ),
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
      where function.oid = to_regprocedure(
        'public.create_expense_with_participants(uuid,uuid,text,numeric,text,numeric,uuid,date,text,text,jsonb)'
      )
        and privilege.grantee = 0
        and privilege.privilege_type = 'EXECUTE'
    ),
  'atomic expense create RPC grants execute only to authenticated callers'
);

select ok(
  exists (
    select 1 from supabase_migrations.schema_migrations
    where version = '202607160001'
  ),
  'append-only atomic expense create migration is present in the local ledger'
);

select * from finish();
rollback;
