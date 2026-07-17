begin;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to service_role;

do $$
begin
  if not exists (
    select 1 from pg_catalog.pg_roles
    where rolname = 'expense_visibility_writer_20260714'
  ) then
    create role expense_visibility_writer_20260714
      nologin noinherit bypassrls;
  end if;
  if not exists (
    select 1 from pg_catalog.pg_roles
    where rolname = 'expense_deposit_writer_20260714'
  ) then
    create role expense_deposit_writer_20260714
      nologin noinherit bypassrls;
  end if;
  if not exists (
    select 1 from pg_catalog.pg_roles
    where rolname = 'expense_receipt_linker_20260714'
  ) then
    create role expense_receipt_linker_20260714
      nologin noinherit bypassrls;
  end if;
end;
$$;

create table private.expense_privacy_audit (
  id uuid primary key default gen_random_uuid(),
  expense_id uuid not null,
  trip_id uuid not null,
  reason_code text not null,
  classified_visibility text not null check (classified_visibility in ('trip', 'private')),
  created_at timestamptz not null default now()
);

create table private.expense_privacy_review (
  id uuid primary key default gen_random_uuid(),
  expense_id uuid not null,
  trip_id uuid not null,
  reason_code text not null,
  classified_visibility text not null check (classified_visibility in ('trip', 'private')),
  created_at timestamptz not null default now()
);

create table private.expense_privacy_backfill_runs (
  id uuid primary key default gen_random_uuid(),
  migration_version text not null unique,
  classified_count bigint not null,
  private_count bigint not null,
  review_count bigint not null,
  completed_at timestamptz not null default now()
);

create table private.trip_deletion_jobs (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null,
  requested_by uuid not null,
  idempotency_key text not null,
  status text not null default 'pending' check (status in ('pending', 'running', 'completed', 'failed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (trip_id, requested_by, idempotency_key)
);

create table private.account_erasure_jobs (
  id uuid primary key default gen_random_uuid(),
  subject_id uuid not null,
  status text not null default 'pending' check (status in ('pending', 'running', 'completed', 'failed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index expense_privacy_audit_expense_idx
  on private.expense_privacy_audit (expense_id);
create unique index expense_privacy_review_expense_idx
  on private.expense_privacy_review (expense_id);
create unique index account_erasure_pending_subject_idx
  on private.account_erasure_jobs (subject_id) where status = 'pending';

revoke all on all tables in schema private from public, anon, authenticated;
grant select, insert, update, delete on all tables in schema private to service_role;

alter table public.expenses add column visibility text;

create or replace function private.apply_expense_visibility(
  p_expense_id uuid,
  p_visibility text
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_visibility not in ('trip', 'private') then
    raise exception 'invalid_visibility';
  end if;
  update public.expenses
  set visibility = p_visibility
  where id = p_expense_id;
  if not found then
    raise exception 'expense_visibility_target_missing';
  end if;
end;
$$;

create or replace function private.apply_deposit_request_status(
  p_expense_id uuid,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_status not in ('pending', 'sent', 'completed') then
    raise exception 'invalid_request_status';
  end if;
  update public.expenses
  set memo = jsonb_set(
    memo::jsonb, '{requestStatus}', to_jsonb(p_status), true
  )::text
  where id = p_expense_id;
  if not found then
    raise exception 'deposit_status_target_missing';
  end if;
end;
$$;

create or replace function private.try_uuid(value text)
returns uuid
language plpgsql
security definer
immutable
set search_path = pg_catalog, public
as $$
begin
  return value::uuid;
exception when others then
  return null;
end;
$$;

create or replace function private.expense_markers_valid(memo_value jsonb)
returns boolean
language plpgsql
security definer
immutable
set search_path = pg_catalog, public
as $$
declare
  payer_type text;
  usage_marker text;
  payment_marker text;
begin
  if memo_value is null or jsonb_typeof(memo_value) <> 'object' then
    return false;
  end if;
  if (memo_value ? 'payerType' and jsonb_typeof(memo_value -> 'payerType') <> 'string')
    or (memo_value ? 'usageType' and jsonb_typeof(memo_value -> 'usageType') <> 'string')
    or (memo_value ? 'paymentType' and jsonb_typeof(memo_value -> 'paymentType') <> 'string')
    or (memo_value ? 'isDeposit' and jsonb_typeof(memo_value -> 'isDeposit') <> 'boolean')
    or (memo_value ? 'isRequest' and jsonb_typeof(memo_value -> 'isRequest') <> 'boolean')
    or memo_value ? 'requestStatus'
  then
    return false;
  end if;
  payer_type := lower(coalesce(memo_value ->> 'payerType', ''));
  usage_marker := lower(coalesce(memo_value ->> 'usageType', ''));
  payment_marker := lower(coalesce(memo_value ->> 'paymentType', ''));
  return payer_type in ('', 'personal', 'individual')
    and usage_marker in ('', 'private', 'individual')
    and payment_marker in ('', 'private', 'personal', 'individual');
end;
$$;

create or replace function private.classify_expense_visibility(payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  memo_text text := payload ->> 'memo';
  memo_value jsonb;
  has_private_marker boolean;
  has_complete_private_marker boolean;
  has_conflict boolean;
begin
  begin
    memo_value := coalesce(nullif(memo_text, ''), '{}')::jsonb;
    if jsonb_typeof(memo_value) <> 'object' then
      return jsonb_build_object('reason', 'malformed_memo', 'visibility', 'trip');
    end if;
  exception when others then
    return jsonb_build_object('reason', 'malformed_memo', 'visibility', 'trip');
  end;

  has_private_marker := (
      jsonb_typeof(memo_value -> 'usageType') = 'string'
      and lower(memo_value ->> 'usageType') = 'private'
    ) or (
      jsonb_typeof(memo_value -> 'paymentType') = 'string'
      and lower(memo_value ->> 'paymentType') = 'private'
    );
  has_complete_private_marker := jsonb_typeof(memo_value -> 'usageType') = 'string'
    and lower(memo_value ->> 'usageType') = 'private'
    and jsonb_typeof(memo_value -> 'paymentType') = 'string'
    and lower(memo_value ->> 'paymentType') = 'private';
  has_conflict := coalesce(payload ->> 'created_by', '') = ''
    or coalesce(payload ->> 'paid_by', '') = ''
    or coalesce(payload ->> 'created_by', '') <> coalesce(payload ->> 'paid_by', '')
    or lower(coalesce(payload ->> 'usage_type', '')) not in ('individual', 'private')
    or not private.expense_markers_valid(memo_value)
    or lower(coalesce(memo_value ->> 'isDeposit', 'false')) = 'true'
    or lower(coalesce(memo_value ->> 'isRequest', 'false')) = 'true'
    or lower(coalesce(memo_value ->> 'payerType', '')) in ('shared', 'common')
    or lower(coalesce(memo_value ->> 'paymentType', '')) in ('shared', 'common')
    or coalesce(payload ->> 'participant_count', '0') !~ '^[0-9]+$'
    or coalesce(payload ->> 'participant_count', '0') <> '0'
    or coalesce(payload ->> 'item_count', '0') !~ '^[0-9]+$'
    or coalesce(payload ->> 'item_count', '0') <> '0'
    or lower(coalesce(payload ->> 'receipt_consistent', 'false')) <> 'true';

  if has_private_marker and has_complete_private_marker and not has_conflict then
    return jsonb_build_object('reason', 'explicit_mobile_private', 'visibility', 'private');
  end if;
  if has_private_marker then
    return jsonb_build_object('reason', 'private_marker_conflict', 'visibility', 'trip');
  end if;
  if lower(coalesce(payload ->> 'receipt_consistent', 'false')) <> 'true' then
    return jsonb_build_object('reason', 'ambiguous_legacy', 'visibility', 'trip');
  end if;
  if lower(coalesce(payload ->> 'usage_type', '')) = 'individual' then
    return jsonb_build_object('reason', 'web_individual_trip_visible', 'visibility', 'trip');
  end if;
  return jsonb_build_object('reason', 'ambiguous_legacy', 'visibility', 'trip');
end;
$$;

create or replace function private.legacy_receipt_reference_safe(
  p_trip_id uuid,
  p_receipt_id uuid,
  p_image_url text
)
returns boolean
language plpgsql
security definer
immutable
set search_path = pg_catalog, public
as $$
declare
  path text[] := string_to_array(p_image_url, '/');
begin
  if path[1] is distinct from 'trips'
    or path[2] is distinct from p_trip_id::text
    or path[3] is distinct from 'receipts'
  then
    return false;
  end if;
  if array_length(path, 1) = 4 then
    return path[4] ~ ('^' || p_receipt_id::text || '\.[^/]+$');
  end if;
  return array_length(path, 1) = 5
    and path[4] = p_receipt_id::text
    and path[5] not in ('', '.', '..');
end;
$$;

update public.receipts receipt
set expense_id = expense.id
from public.expenses expense
where expense.receipt_id = receipt.id
  and receipt.expense_id is null
  and receipt.trip_id = expense.trip_id
  and receipt.created_by = expense.created_by
  and private.legacy_receipt_reference_safe(
    expense.trip_id, receipt.id, receipt.image_url
  );

create or replace function private.backfill_expense_privacy(p_expense_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  expense_row public.expenses%rowtype;
  classification jsonb;
  reason_code text;
  classified_visibility text;
  processed integer := 0;
  participant_count integer;
  item_count integer;
  receipt_consistent boolean;
begin
  for expense_row in
    select expense.*
    from public.expenses expense
    where (p_expense_ids is null or expense.id = any(p_expense_ids))
      and expense.visibility is distinct from 'private'
      and not exists (
        select 1 from private.expense_privacy_audit audit
        where audit.expense_id = expense.id
      )
      and (
        not exists (select 1 from private.expense_privacy_backfill_runs)
        or expense.created_at <= (
          select max(completed_at) from private.expense_privacy_backfill_runs
        )
      )
    order by expense.id
    for update
  loop
    select count(*) into participant_count
    from public.expense_participants participant
    where participant.expense_id = expense_row.id;

    select count(*) into item_count
    from public.expense_items item
    where item.expense_id = expense_row.id;

    select
      not exists (
        select 1
        from public.receipts receipt
        where (receipt.id = expense_row.receipt_id or receipt.expense_id = expense_row.id)
          and (
            receipt.trip_id <> expense_row.trip_id
            or receipt.created_by <> expense_row.created_by
            or (receipt.expense_id is not null and receipt.expense_id <> expense_row.id)
          )
      )
      and (
        expense_row.receipt_id is null
        or exists (
          select 1 from public.receipts receipt
          where receipt.id = expense_row.receipt_id
            and receipt.trip_id = expense_row.trip_id
            and receipt.created_by = expense_row.created_by
            and receipt.expense_id = expense_row.id
            and private.legacy_receipt_reference_safe(
              expense_row.trip_id, receipt.id, receipt.image_url
            )
        )
      )
    into receipt_consistent;

    classification := private.classify_expense_visibility(jsonb_build_object(
      'created_by', expense_row.created_by,
      'paid_by', expense_row.paid_by,
      'usage_type', expense_row.usage_type,
      'memo', expense_row.memo,
      'participant_count', participant_count,
      'item_count', item_count,
      'receipt_consistent', receipt_consistent
    ));
    reason_code := classification ->> 'reason';
    classified_visibility := classification ->> 'visibility';

    perform private.apply_expense_visibility(
      expense_row.id, classified_visibility
    );

    insert into private.expense_privacy_audit (
      expense_id, trip_id, reason_code, classified_visibility
    ) values (
      expense_row.id, expense_row.trip_id, reason_code, classified_visibility
    ) on conflict (expense_id) do nothing;
    if reason_code in ('private_marker_conflict', 'malformed_memo', 'ambiguous_legacy') then
      insert into private.expense_privacy_review (
        expense_id, trip_id, reason_code, classified_visibility
      ) values (
        expense_row.id, expense_row.trip_id, reason_code, classified_visibility
      ) on conflict (expense_id) do nothing;
    end if;
    processed := processed + 1;
  end loop;
  return processed;
end;
$$;

revoke all on function private.classify_expense_visibility(jsonb) from public, anon, authenticated;
revoke all on function private.backfill_expense_privacy(uuid[]) from public, anon, authenticated;
grant execute on function private.classify_expense_visibility(jsonb) to service_role;
grant execute on function private.backfill_expense_privacy(uuid[]) to service_role;

do $$
declare
  expense_ids uuid[];
  classified_count integer;
begin
  select array_agg(id order by id) into expense_ids from public.expenses;
  classified_count := private.backfill_expense_privacy(expense_ids);
  insert into private.expense_privacy_backfill_runs (
    migration_version, classified_count, private_count, review_count, completed_at
  ) values (
    '202607140001',
    classified_count,
    (select count(*) from public.expenses where visibility = 'private'),
    (select count(*) from private.expense_privacy_review),
    now()
  );
end;
$$;

alter table public.expenses alter column visibility set default 'trip';
alter table public.expenses alter column visibility set not null;
alter table public.expenses add constraint expenses_visibility_check
  check (visibility in ('trip', 'private'));

create or replace function private.try_json_object(value text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  parsed jsonb;
begin
  parsed := coalesce(nullif(value, ''), '{}')::jsonb;
  if jsonb_typeof(parsed) <> 'object' then
    return null;
  end if;
  return parsed;
exception when others then
  return null;
end;
$$;

create or replace function private.expense_receipt_consistent(
  p_expense_id uuid,
  p_trip_id uuid,
  p_created_by uuid,
  p_receipt_id uuid
)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  select
    not exists (
      select 1 from public.receipts receipt
      where (receipt.id = p_receipt_id or receipt.expense_id = p_expense_id)
        and (
          receipt.trip_id <> p_trip_id
          or receipt.created_by <> p_created_by
          or (receipt.expense_id is not null and receipt.expense_id <> p_expense_id)
        )
    )
    and (
      p_receipt_id is null
      or exists (
        select 1 from public.receipts receipt
        where receipt.id = p_receipt_id
          and receipt.trip_id = p_trip_id
          and receipt.created_by = p_created_by
          and (receipt.expense_id is null or receipt.expense_id = p_expense_id)
          and private.legacy_receipt_reference_safe(
            p_trip_id, receipt.id, receipt.image_url
          )
      )
    );
$$;

create or replace function private.expense_invariant_valid(expense public.expenses)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  memo_value jsonb := private.try_json_object(expense.memo);
begin
  if expense.visibility <> 'private' then
    return true;
  end if;
  if expense.created_by <> expense.paid_by
    or lower(expense.usage_type) not in ('individual', 'private')
    or (memo_value is not null and not private.expense_markers_valid(memo_value))
    or lower(coalesce(memo_value ->> 'isDeposit', 'false')) = 'true'
    or lower(coalesce(memo_value ->> 'isRequest', 'false')) = 'true'
    or lower(coalesce(memo_value ->> 'payerType', '')) in ('shared', 'common')
    or lower(coalesce(memo_value ->> 'paymentType', '')) in ('shared', 'common')
    or exists (select 1 from public.expense_participants where expense_id = expense.id)
    or exists (select 1 from public.expense_items where expense_id = expense.id)
    or not private.expense_receipt_consistent(
      expense.id, expense.trip_id, expense.created_by, expense.receipt_id
    )
  then
    return false;
  end if;
  return true;
end;
$$;

create or replace function private.guard_expense_protected_update()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  trusted_owner name;
  old_memo jsonb;
  new_memo jsonb;
  old_is_deposit boolean;
  new_is_deposit boolean;
  old_is_request boolean;
  new_is_request boolean;
begin
  if new.visibility is distinct from old.visibility then
    select pg_catalog.pg_get_userbyid(function.proowner)
    into trusted_owner
    from pg_catalog.pg_proc function
    where function.oid =
      'private.apply_expense_visibility(uuid,text)'::pg_catalog.regprocedure;
    if current_user::name is distinct from trusted_owner then
      raise exception 'expense_visibility_rpc_required';
    end if;
  end if;

  begin
    old_memo := coalesce(nullif(old.memo, ''), '{}')::jsonb;
    if jsonb_typeof(old_memo) <> 'object' then
      old_memo := null;
    end if;
  exception when others then
    old_memo := null;
  end;
  begin
    new_memo := coalesce(nullif(new.memo, ''), '{}')::jsonb;
    if jsonb_typeof(new_memo) <> 'object' then
      new_memo := null;
    end if;
  exception when others then
    new_memo := null;
  end;

  old_is_deposit := lower(coalesce(old_memo ->> 'isDeposit', 'false')) = 'true';
  new_is_deposit := lower(coalesce(new_memo ->> 'isDeposit', 'false')) = 'true';
  old_is_request := lower(coalesce(old_memo ->> 'isRequest', 'false')) = 'true';
  new_is_request := lower(coalesce(new_memo ->> 'isRequest', 'false')) = 'true';

  if old_is_deposit is distinct from new_is_deposit
    or old_is_request is distinct from new_is_request
    or old_memo -> 'requestStatus' is distinct from new_memo -> 'requestStatus'
  then
    select pg_catalog.pg_get_userbyid(function.proowner)
    into trusted_owner
    from pg_catalog.pg_proc function
    where function.oid =
      'private.apply_deposit_request_status(uuid,text)'::pg_catalog.regprocedure;
    if current_user::name is distinct from trusted_owner then
      raise exception 'deposit_memo_protected';
    end if;
  end if;
  return new;
end;
$$;

create trigger expense_protected_update_guard
before update of visibility, memo on public.expenses
for each row execute function private.guard_expense_protected_update();

create or replace function private.expense_security_bridge()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor uuid := auth.uid();
  classification jsonb;
begin
  if tg_op = 'INSERT' then
    if new.created_by is null then
      new.created_by := actor;
    end if;
    if actor is not null and new.created_by is distinct from actor then
      raise exception 'expense_creator_mismatch';
    end if;
    if new.visibility = 'trip' and lower(new.usage_type) = 'private' then
      classification := private.classify_expense_visibility(jsonb_build_object(
        'created_by', new.created_by,
        'paid_by', new.paid_by,
        'usage_type', new.usage_type,
        'memo', new.memo,
        'participant_count', 0,
        'item_count', 0,
        'receipt_consistent', true
      ));
      if classification ->> 'visibility' = 'private' then
        new.visibility := 'private';
      end if;
    end if;
  else
    if new.created_by is distinct from old.created_by then
      raise exception 'expense_creator_immutable';
    end if;
    if new.trip_id is distinct from old.trip_id then
      raise exception 'expense_trip_immutable';
    end if;
  end if;

  if new.created_by is null then
    raise exception 'expense_creator_required';
  end if;
  if new.visibility = 'private'
    and (
      (private.try_json_object(new.memo) is not null
        and not private.expense_markers_valid(private.try_json_object(new.memo)))
      or (tg_op = 'INSERT' and private.try_json_object(new.memo) is null)
    )
  then
    raise exception 'private_expense_markers_invalid';
  end if;
  if not private.expense_receipt_consistent(
    new.id, new.trip_id, new.created_by, new.receipt_id
  ) then
    raise exception 'expense_receipt_inconsistent';
  end if;
  if not private.expense_invariant_valid(new) then
    raise exception 'private_expense_invariant';
  end if;
  return new;
end;
$$;

create trigger expense_security_bridge
before insert or update on public.expenses
for each row execute function private.expense_security_bridge();

create or replace function private.link_expense_draft_receipt()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  linked_count integer;
begin
  if new.receipt_id is null then
    return new;
  end if;
  update public.receipts receipt
  set expense_id = new.id
  where receipt.id = new.receipt_id
    and receipt.expense_id is null
    and receipt.trip_id = new.trip_id
    and receipt.created_by = new.created_by
    and private.legacy_receipt_reference_safe(
      new.trip_id, receipt.id, receipt.image_url
  );
  get diagnostics linked_count = row_count;
  if linked_count <> 1 then
    raise exception 'receipt_initial_link_failed';
  end if;
  return new;
end;
$$;

create trigger expense_draft_receipt_link
after insert on public.expenses
for each row execute function private.link_expense_draft_receipt();

create or replace function private.expense_read_access(p_expense_id uuid)
returns boolean
language sql
security definer
stable
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.expenses expense
    where expense.id = p_expense_id
      and public.is_trip_member(expense.trip_id)
      and (expense.visibility = 'trip' or expense.created_by = auth.uid())
  );
$$;

create or replace function private.expense_write_access(p_expense_id uuid)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.expenses expense
    where expense.id = p_expense_id
      and public.is_trip_member(expense.trip_id)
      and public.trip_role(expense.trip_id) in ('owner', 'editor')
      and expense.created_by = auth.uid()
      and expense.visibility = 'trip'
  );
$$;

create or replace function private.guard_expense_child()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  parent_id uuid;
  parent_visibility text;
begin
  parent_id := case when tg_op = 'DELETE' then old.expense_id else new.expense_id end;
  if tg_op = 'UPDATE' and new.expense_id is distinct from old.expense_id then
    raise exception 'expense_child_parent_immutable';
  end if;
  select visibility into parent_visibility
  from public.expenses where id = parent_id for key share;
  if not found then
    if tg_op = 'DELETE' then
      return old;
    end if;
    raise exception 'expense_parent_missing';
  end if;
  if tg_op <> 'DELETE' and parent_visibility = 'private' then
    raise exception 'private_expense_has_no_children';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;

create trigger expense_participant_guard
before insert or update or delete on public.expense_participants
for each row execute function private.guard_expense_child();
create trigger expense_item_guard
before insert or update or delete on public.expense_items
for each row execute function private.guard_expense_child();

create or replace function private.guard_expense_item_member()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  item_id uuid;
  parent_visibility text;
begin
  item_id := case when tg_op = 'DELETE' then old.expense_item_id else new.expense_item_id end;
  if tg_op = 'UPDATE' and new.expense_item_id is distinct from old.expense_item_id then
    raise exception 'expense_item_member_parent_immutable';
  end if;
  select expense.visibility into parent_visibility
  from public.expense_items item
  join public.expenses expense on expense.id = item.expense_id
  where item.id = item_id
  for key share of expense;
  if not found then
    if tg_op = 'DELETE' then
      return old;
    end if;
    raise exception 'expense_item_parent_missing';
  end if;
  if tg_op <> 'DELETE' and parent_visibility = 'private' then
    raise exception 'private_expense_has_no_children';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;

create trigger expense_item_member_guard
before insert or update or delete on public.expense_item_members
for each row execute function private.guard_expense_item_member();

create or replace function private.receipt_security_bridge()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor uuid := auth.uid();
  parent_trip uuid;
  parent_creator uuid;
begin
  if tg_op = 'INSERT' then
    if new.created_by is null then
      new.created_by := actor;
    end if;
    if actor is not null and new.created_by is distinct from actor then
      raise exception 'receipt_creator_mismatch';
    end if;
  else
    if new.created_by is distinct from old.created_by
      or new.trip_id is distinct from old.trip_id
    then
      raise exception 'receipt_identity_immutable';
    end if;
  end if;
  if new.created_by is null then
    raise exception 'receipt_creator_required';
  end if;
  if new.expense_id is not null then
    select trip_id, created_by into parent_trip, parent_creator
    from public.expenses where id = new.expense_id for update;
    if not found
      or parent_trip is distinct from new.trip_id
      or parent_creator is distinct from new.created_by
    then
      raise exception 'receipt_expense_inconsistent';
    end if;
  end if;
  return new;
end;
$$;

create trigger receipt_security_bridge
before insert or update on public.receipts
for each row execute function private.receipt_security_bridge();

create or replace function private.guard_receipt_expense_update()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  trusted_owner name;
begin
  select pg_catalog.pg_get_userbyid(function.proowner)
  into trusted_owner
  from pg_catalog.pg_proc function
  where function.oid =
    'private.link_expense_draft_receipt()'::pg_catalog.regprocedure;
  if current_user::name is distinct from trusted_owner
    or old.expense_id is not null
    or new.expense_id is null
    or new.trip_id is distinct from old.trip_id
    or new.created_by is distinct from old.created_by
    or not private.legacy_receipt_reference_safe(
      old.trip_id, old.id, old.image_url
    )
    or not exists (
      select 1
      from public.expenses expense
      where expense.id = new.expense_id
        and expense.receipt_id = old.id
        and expense.trip_id = old.trip_id
        and expense.created_by = old.created_by
    )
  then
    raise exception 'receipt_expense_link_immutable';
  end if;
  return new;
end;
$$;

create trigger receipt_expense_update_guard
before update of expense_id on public.receipts
for each row execute function private.guard_receipt_expense_update();

create or replace function private.receipt_read_access(p_receipt_id uuid)
returns boolean
language sql
security definer
stable
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.receipts receipt
    where receipt.id = p_receipt_id
      and public.is_trip_member(receipt.trip_id)
      and (
        (receipt.expense_id is null and receipt.created_by = auth.uid())
        or (receipt.expense_id is not null and private.expense_read_access(receipt.expense_id))
      )
  );
$$;

create or replace function private.receipt_write_access(p_receipt_id uuid)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.receipts receipt
    where receipt.id = p_receipt_id
      and public.is_trip_member(receipt.trip_id)
      and public.trip_role(receipt.trip_id) in ('owner', 'editor')
      and receipt.created_by = auth.uid()
      and (
        receipt.expense_id is null
        or exists (
          select 1 from public.expenses expense
          where expense.id = receipt.expense_id and expense.created_by = auth.uid()
        )
      )
  );
$$;

create or replace function private.receipt_insert_access(
  p_trip_id uuid, p_expense_id uuid, p_created_by uuid
)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  select public.is_trip_member(p_trip_id)
    and public.trip_role(p_trip_id) in ('owner', 'editor')
    and p_created_by = auth.uid()
    and (
      p_expense_id is null
      or exists (
        select 1 from public.expenses expense
        where expense.id = p_expense_id
          and expense.trip_id = p_trip_id
          and expense.created_by = auth.uid()
      )
    );
$$;

revoke update on public.expenses from anon, authenticated;
grant update (
  currency, expense_date, fx_rate, memo, paid_by, place_id, receipt_id,
  schedule_id, settlement_status, split_type, title, total_amount, updated_at, usage_type
) on public.expenses to authenticated;

drop policy if exists "expenses_read" on public.expenses;
drop policy if exists "expenses_insert_editor" on public.expenses;
drop policy if exists "expenses_update_editor_owner" on public.expenses;
drop policy if exists "expenses_delete_editor_owner" on public.expenses;
create policy "expenses_select_canonical" on public.expenses
  for select to authenticated
  using (
    public.is_trip_member(trip_id)
    and (visibility = 'trip' or created_by = auth.uid())
  );
create policy "expenses_insert_canonical" on public.expenses
  for insert to authenticated
  with check (
    public.is_trip_member(trip_id)
    and public.trip_role(trip_id) in ('owner', 'editor')
    and created_by = auth.uid()
  );
create policy "expenses_update_canonical" on public.expenses
  for update to authenticated
  using (
    public.is_trip_member(trip_id)
    and public.trip_role(trip_id) in ('owner', 'editor')
    and created_by = auth.uid()
  )
  with check (
    public.is_trip_member(trip_id)
    and public.trip_role(trip_id) in ('owner', 'editor')
    and created_by = auth.uid()
  );
create policy "expenses_delete_canonical" on public.expenses
  for delete to authenticated
  using (
    public.is_trip_member(trip_id)
    and public.trip_role(trip_id) in ('owner', 'editor')
    and created_by = auth.uid()
  );

drop policy if exists "expense_participants_read" on public.expense_participants;
drop policy if exists "expense_participants_write_editor" on public.expense_participants;
create policy "expense_participants_select_canonical" on public.expense_participants
  for select to authenticated using (private.expense_read_access(expense_id));
create policy "expense_participants_insert_canonical" on public.expense_participants
  for insert to authenticated with check (private.expense_write_access(expense_id));
create policy "expense_participants_update_canonical" on public.expense_participants
  for update to authenticated
  using (private.expense_write_access(expense_id))
  with check (private.expense_write_access(expense_id));
create policy "expense_participants_delete_canonical" on public.expense_participants
  for delete to authenticated using (private.expense_write_access(expense_id));

drop policy if exists "expense_items_read" on public.expense_items;
drop policy if exists "expense_items_write_editor" on public.expense_items;
create policy "expense_items_select_canonical" on public.expense_items
  for select to authenticated using (private.expense_read_access(expense_id));
create policy "expense_items_insert_canonical" on public.expense_items
  for insert to authenticated with check (private.expense_write_access(expense_id));
create policy "expense_items_update_canonical" on public.expense_items
  for update to authenticated
  using (private.expense_write_access(expense_id))
  with check (private.expense_write_access(expense_id));
create policy "expense_items_delete_canonical" on public.expense_items
  for delete to authenticated using (private.expense_write_access(expense_id));

drop policy if exists "expense_item_members_read" on public.expense_item_members;
drop policy if exists "expense_item_members_write_editor" on public.expense_item_members;
create policy "expense_item_members_select_canonical" on public.expense_item_members
  for select to authenticated using (
    private.expense_read_access((select expense_id from public.expense_items where id = expense_item_id))
  );
create policy "expense_item_members_insert_canonical" on public.expense_item_members
  for insert to authenticated with check (
    private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id))
  );
create policy "expense_item_members_update_canonical" on public.expense_item_members
  for update to authenticated
  using (
    private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id))
  )
  with check (
    private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id))
  );
create policy "expense_item_members_delete_canonical" on public.expense_item_members
  for delete to authenticated using (
    private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id))
  );

drop policy if exists "receipts_read" on public.receipts;
drop policy if exists "receipts_insert_editor" on public.receipts;
drop policy if exists "receipts_update_editor_owner" on public.receipts;
drop policy if exists "receipts_delete_editor_owner" on public.receipts;
create policy "receipts_select_canonical" on public.receipts
  for select to authenticated using (private.receipt_read_access(id));
create policy "receipts_insert_canonical" on public.receipts
  for insert to authenticated
  with check (private.receipt_insert_access(trip_id, expense_id, created_by));
create policy "receipts_update_canonical" on public.receipts
  for update to authenticated
  using (private.receipt_write_access(id))
  with check (private.receipt_write_access(id));
create policy "receipts_delete_canonical" on public.receipts
  for delete to authenticated using (private.receipt_write_access(id));

grant execute on function private.expense_read_access(uuid) to authenticated;
grant execute on function private.expense_write_access(uuid) to authenticated;
grant execute on function private.receipt_read_access(uuid) to authenticated;
grant execute on function private.receipt_write_access(uuid) to authenticated;
grant execute on function private.receipt_insert_access(uuid, uuid, uuid) to authenticated;

create or replace function public.set_expense_visibility(
  p_expense_id uuid,
  p_visibility text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  expense_row public.expenses%rowtype;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if p_visibility not in ('trip', 'private') then
    raise exception 'invalid_visibility';
  end if;
  if p_visibility = 'private' then
    perform pg_advisory_xact_lock(hashtextextended(p_expense_id::text, 70140001));
  end if;
  select * into expense_row from public.expenses
  where id = p_expense_id
    and created_by = auth.uid()
    and public.trip_role(trip_id) in ('owner', 'editor')
  for key share;
  if not found then
    raise exception 'expense_visibility_denied';
  end if;
  if p_visibility = 'private' then
    select * into expense_row from public.expenses
    where id = p_expense_id for update;
  end if;
  if expense_row.created_by <> auth.uid()
    or public.trip_role(expense_row.trip_id) not in ('owner', 'editor')
  then
    raise exception 'expense_visibility_denied';
  end if;
  perform private.apply_expense_visibility(p_expense_id, p_visibility);
  return p_expense_id;
end;
$$;

create or replace function public.update_deposit_request_status(
  p_expense_id uuid,
  p_status text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  expense_row public.expenses%rowtype;
  memo_value jsonb;
  current_status text;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if p_status not in ('pending', 'sent', 'completed') then
    raise exception 'invalid_request_status';
  end if;
  select * into expense_row from public.expenses
  where id = p_expense_id for update;
  if not found or not public.is_trip_member(expense_row.trip_id) then
    raise exception 'expense_not_found';
  end if;
  memo_value := private.try_json_object(expense_row.memo);
  if memo_value is null
    or lower(coalesce(memo_value ->> 'isDeposit', 'false')) <> 'true'
    or lower(coalesce(memo_value ->> 'isRequest', 'false')) <> 'true'
    or expense_row.visibility <> 'trip'
  then
    raise exception 'not_deposit_request';
  end if;
  current_status := coalesce(memo_value ->> 'requestStatus', 'pending');
  if (p_status = 'sent' and auth.uid() = expense_row.paid_by and current_status = 'pending')
    or (p_status = 'completed' and auth.uid() = expense_row.created_by and current_status = 'sent')
    or (p_status = 'pending' and auth.uid() = expense_row.created_by)
  then
    perform private.apply_deposit_request_status(p_expense_id, p_status);
    return p_expense_id;
  end if;
  raise exception 'deposit_status_denied';
end;
$$;

create or replace function public.request_trip_deletion(
  p_trip_id uuid,
  p_idempotency_key text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  job_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if nullif(btrim(p_idempotency_key), '') is null then
    raise exception 'idempotency_key_required';
  end if;
  if public.trip_role(p_trip_id) is distinct from 'owner' then
    raise exception 'trip_deletion_owner_required';
  end if;
  insert into private.trip_deletion_jobs (trip_id, requested_by, idempotency_key)
  values (p_trip_id, auth.uid(), p_idempotency_key)
  on conflict (trip_id, requested_by, idempotency_key)
  do update set updated_at = private.trip_deletion_jobs.updated_at
  returning id into job_id;
  return job_id;
end;
$$;

create or replace function private.request_account_erasure(p_subject_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  job_id uuid;
begin
  if p_subject_id is null then
    raise exception 'subject_required';
  end if;
  insert into private.account_erasure_jobs (subject_id)
  values (p_subject_id)
  on conflict (subject_id) where status = 'pending'
  do update set updated_at = private.account_erasure_jobs.updated_at
  returning id into job_id;
  return job_id;
end;
$$;

revoke all on function public.set_expense_visibility(uuid, text) from public, anon;
revoke all on function public.update_deposit_request_status(uuid, text) from public, anon;
revoke all on function public.request_trip_deletion(uuid, text) from public, anon;
grant execute on function public.set_expense_visibility(uuid, text) to authenticated;
grant execute on function public.update_deposit_request_status(uuid, text) to authenticated;
grant execute on function public.request_trip_deletion(uuid, text) to authenticated;
revoke all on function private.request_account_erasure(uuid) from public, anon, authenticated;
grant execute on function private.request_account_erasure(uuid) to service_role;

create or replace function private.receipt_object_access(p_name text, p_write boolean)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  path text[] := string_to_array(p_name, '/');
  path_trip_id uuid;
  path_receipt_id uuid;
  receipt_row public.receipts%rowtype;
begin
  if array_length(path, 1) <> 5
    or path[1] <> 'trips'
    or path[3] <> 'receipts'
    or path[5] in ('', '.', '..')
  then
    return false;
  end if;
  begin
    path_trip_id := private.try_uuid(path[2]);
    path_receipt_id := private.try_uuid(path[4]);
  exception when others then
    return false;
  end;
  if path_trip_id is null or path_receipt_id is null then
    return false;
  end if;
  select * into receipt_row from public.receipts
  where id = path_receipt_id and trip_id = path_trip_id;
  if not found then
    return false;
  end if;
  if p_write then
    return receipt_row.created_by = auth.uid()
      and private.receipt_write_access(receipt_row.id);
  end if;
  return private.receipt_read_access(receipt_row.id);
end;
$$;

grant execute on function private.receipt_object_access(text, boolean) to authenticated;

drop policy if exists "trip_storage_member_read" on storage.objects;
drop policy if exists "trip_storage_editor_write" on storage.objects;

create policy "expense_storage_select" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'trip-assets'
    and (
      ((storage.foldername(name))[1] = 'avatars')
      or (
        (storage.foldername(name))[1] = 'shopping'
        and public.is_trip_member(private.try_uuid((storage.foldername(name))[2]))
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (
          (storage.foldername(name))[3] in ('covers', 'photos', 'places')
          or (
            array_length(string_to_array(name, '/'), 1) = 3
            and (string_to_array(name, '/'))[3] ~ '^cover_[0-9]+\.jpg$'
          )
        )
        and public.is_trip_member(private.try_uuid((storage.foldername(name))[2]))
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (storage.foldername(name))[3] = 'receipts'
        and private.receipt_object_access(name, false)
      )
    )
  );

create policy "expense_storage_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'trip-assets'
    and (
      (
        (storage.foldername(name))[1] = 'avatars'
        and (storage.foldername(name))[2] = auth.uid()::text
      )
      or (
        (storage.foldername(name))[1] = 'shopping'
        and public.is_trip_member(private.try_uuid((storage.foldername(name))[2]))
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (
          (storage.foldername(name))[3] in ('covers', 'photos', 'places')
          or (
            array_length(string_to_array(name, '/'), 1) = 3
            and (string_to_array(name, '/'))[3] ~ '^cover_[0-9]+\.jpg$'
          )
        )
        and public.trip_role(private.try_uuid((storage.foldername(name))[2])) in ('owner', 'editor')
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (storage.foldername(name))[3] = 'receipts'
        and private.receipt_object_access(name, true)
      )
    )
  );

create policy "expense_storage_update" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'trip-assets'
    and (
      (
        (storage.foldername(name))[1] = 'avatars'
        and (storage.foldername(name))[2] = auth.uid()::text
      )
      or (
        (storage.foldername(name))[1] = 'shopping'
        and public.is_trip_member(private.try_uuid((storage.foldername(name))[2]))
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (
          (storage.foldername(name))[3] in ('covers', 'photos', 'places')
          or (
            array_length(string_to_array(name, '/'), 1) = 3
            and (string_to_array(name, '/'))[3] ~ '^cover_[0-9]+\.jpg$'
          )
        )
        and public.trip_role(private.try_uuid((storage.foldername(name))[2])) in ('owner', 'editor')
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (storage.foldername(name))[3] = 'receipts'
        and private.receipt_object_access(name, true)
      )
    )
  )
  with check (
    bucket_id = 'trip-assets'
    and (
      (
        (storage.foldername(name))[1] = 'avatars'
        and (storage.foldername(name))[2] = auth.uid()::text
      )
      or (
        (storage.foldername(name))[1] = 'shopping'
        and public.is_trip_member(private.try_uuid((storage.foldername(name))[2]))
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (
          (storage.foldername(name))[3] in ('covers', 'photos', 'places')
          or (
            array_length(string_to_array(name, '/'), 1) = 3
            and (string_to_array(name, '/'))[3] ~ '^cover_[0-9]+\.jpg$'
          )
        )
        and public.trip_role(private.try_uuid((storage.foldername(name))[2])) in ('owner', 'editor')
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (storage.foldername(name))[3] = 'receipts'
        and private.receipt_object_access(name, true)
      )
    )
  );

create policy "expense_storage_delete" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'trip-assets'
    and (
      (
        (storage.foldername(name))[1] = 'avatars'
        and (storage.foldername(name))[2] = auth.uid()::text
      )
      or (
        (storage.foldername(name))[1] = 'shopping'
        and public.trip_role(private.try_uuid((storage.foldername(name))[2])) = 'owner'
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (
          (storage.foldername(name))[3] in ('covers', 'photos', 'places')
          or (
            array_length(string_to_array(name, '/'), 1) = 3
            and (string_to_array(name, '/'))[3] ~ '^cover_[0-9]+\.jpg$'
          )
        )
        and public.trip_role(private.try_uuid((storage.foldername(name))[2])) in ('owner', 'editor')
      )
      or (
        (storage.foldername(name))[1] = 'trips'
        and (storage.foldername(name))[3] = 'receipts'
        and private.receipt_object_access(name, true)
      )
    )
  );

create index expenses_trip_visibility_creator_idx
  on public.expenses (trip_id, visibility, created_by);
create index expense_items_expense_id_idx
  on public.expense_items (expense_id);
create index receipts_expense_id_idx
  on public.receipts (expense_id) where expense_id is not null;

revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.expense_read_access(uuid) to authenticated;
grant execute on function private.expense_write_access(uuid) to authenticated;
grant execute on function private.receipt_read_access(uuid) to authenticated;
grant execute on function private.receipt_write_access(uuid) to authenticated;
grant execute on function private.receipt_insert_access(uuid, uuid, uuid) to authenticated;
grant execute on function private.receipt_object_access(text, boolean) to authenticated;
grant execute on function private.try_uuid(text) to authenticated;
grant execute on function private.classify_expense_visibility(jsonb) to service_role;
grant execute on function private.backfill_expense_privacy(uuid[]) to service_role;
grant execute on function private.request_account_erasure(uuid) to service_role;

grant usage, create on schema private to
  expense_visibility_writer_20260714,
  expense_deposit_writer_20260714,
  expense_receipt_linker_20260714;
grant usage on schema public to
  expense_visibility_writer_20260714,
  expense_deposit_writer_20260714,
  expense_receipt_linker_20260714;
grant select (id) on public.expenses to expense_visibility_writer_20260714;
grant update (visibility) on public.expenses to expense_visibility_writer_20260714;
grant select (id, memo) on public.expenses to expense_deposit_writer_20260714;
grant update (memo) on public.expenses to expense_deposit_writer_20260714;
grant select (id, receipt_id, trip_id, created_by) on public.expenses
  to expense_receipt_linker_20260714;
grant select (id, expense_id, trip_id, created_by, image_url) on public.receipts
  to expense_receipt_linker_20260714;
grant update (expense_id) on public.receipts
  to expense_receipt_linker_20260714;
grant execute on function private.legacy_receipt_reference_safe(uuid, uuid, text)
  to expense_receipt_linker_20260714;

grant expense_visibility_writer_20260714,
  expense_deposit_writer_20260714,
  expense_receipt_linker_20260714 to postgres;
alter function private.apply_expense_visibility(uuid, text)
  owner to expense_visibility_writer_20260714;
alter function private.apply_deposit_request_status(uuid, text)
  owner to expense_deposit_writer_20260714;
alter function private.link_expense_draft_receipt()
  owner to expense_receipt_linker_20260714;
grant execute on function private.apply_expense_visibility(uuid, text) to postgres;
grant execute on function private.apply_deposit_request_status(uuid, text) to postgres;
revoke create on schema private from
  expense_visibility_writer_20260714,
  expense_deposit_writer_20260714,
  expense_receipt_linker_20260714;
revoke expense_visibility_writer_20260714,
  expense_deposit_writer_20260714,
  expense_receipt_linker_20260714 from postgres;

commit;
