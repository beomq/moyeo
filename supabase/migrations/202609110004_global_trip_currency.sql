begin;

-- Preserve every stored legacy amount before changing precision.  Dropping the
-- expression materializes the generated values as ordinary column values.
alter table public.expenses alter column amount_base drop expression;
alter table public.expenses alter column total_amount type numeric(24,4);
alter table public.expenses alter column amount_base type numeric(24,4);
alter table public.expenses alter column fx_rate type numeric(30,12);
alter table public.expense_participants alter column amount type numeric(24,4);

create table public.expense_currency_ledger (
  expense_id uuid primary key references public.expenses(id) on delete cascade,
  original_amount_minor bigint not null check (original_amount_minor >= 0),
  original_currency text not null references public.currency_catalog(code),
  base_amount_minor bigint not null check (base_amount_minor >= 0),
  base_currency text not null references public.currency_catalog(code),
  fx_to_base numeric(30,12) not null check (fx_to_base > 0),
  fx_kind text not null check (fx_kind in ('same_currency','reference','manual_actual','legacy_unknown')),
  provider text,
  quoted_at timestamptz,
  rate_date date,
  fetched_at timestamptz,
  confirmed_by uuid references public.profiles(id) on delete set null,
  confirmed_at timestamptz not null default now(),
  constraint expense_currency_ledger_provenance check (
    (fx_kind = 'same_currency' and original_currency = base_currency and fx_to_base = 1
      and provider is null and quoted_at is null and rate_date is null and fetched_at is null)
    or (fx_kind = 'reference' and provider is not null and btrim(provider) <> ''
      and quoted_at is not null and rate_date is not null and fetched_at is not null)
    or (fx_kind = 'manual_actual'
      and provider is null and quoted_at is null and rate_date is null and fetched_at is null)
    or fx_kind = 'legacy_unknown'
  )
);

create table public.expense_participant_minor (
  expense_participant_id uuid primary key references public.expense_participants(id) on delete cascade,
  amount_minor bigint not null check (amount_minor >= 0)
);

create table public.expense_currency_drafts (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  schedule_id uuid references public.schedules(id) on delete set null,
  place_id uuid references public.places(id) on delete set null,
  title text not null,
  total_amount_minor bigint not null check (total_amount_minor >= 0),
  currency text not null references public.currency_catalog(code),
  paid_by uuid not null references public.profiles(id),
  expense_date date not null,
  memo text,
  usage_type text not null,
  participant_ids uuid[] not null,
  created_by uuid not null references public.profiles(id) on delete cascade,
  idempotency_key text not null check (btrim(idempotency_key) <> ''),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (created_by, idempotency_key)
);

create table public.base_currency_change_reviews (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  old_base_currency text not null references public.currency_catalog(code),
  new_base_currency text not null references public.currency_catalog(code),
  status text not null check (status in ('pending','needs_manual_review','applied')),
  created_by uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  applied_at timestamptz,
  expense_count bigint not null,
  draft_count bigint not null
);

create table public.base_currency_change_review_expenses (
  review_id uuid not null references public.base_currency_change_reviews(id) on delete cascade,
  expense_id uuid not null references public.expenses(id) on delete cascade,
  original_amount_minor bigint,
  original_currency text,
  old_base_amount_minor bigint,
  new_base_amount_minor bigint,
  old_fx_to_base numeric(30,12),
  new_fx_to_base numeric(30,12),
  old_fx_kind text,
  new_fx_kind text,
  old_provider text,
  new_provider text,
  old_quoted_at timestamptz,
  new_quoted_at timestamptz,
  old_rate_date date,
  new_rate_date date,
  old_fetched_at timestamptz,
  new_fetched_at timestamptz,
  expense_snapshot jsonb not null,
  primary key (review_id, expense_id)
);

create table public.base_currency_change_review_participants (
  review_id uuid not null,
  expense_participant_id uuid not null references public.expense_participants(id) on delete cascade,
  user_id uuid not null references public.profiles(id),
  old_amount_minor bigint not null,
  new_amount_minor bigint not null,
  participant_snapshot jsonb not null,
  primary key (review_id, expense_participant_id),
  foreign key (review_id) references public.base_currency_change_reviews(id) on delete cascade
);

create table private.currency_expense_idempotency (
  created_by uuid not null,
  idempotency_key text not null,
  expense_id uuid not null references public.expenses(id) on delete cascade,
  payload jsonb not null,
  primary key (created_by, idempotency_key)
);
create table private.currency_draft_finalizations (
  draft_id uuid primary key,
  expense_id uuid not null references public.expenses(id) on delete cascade
);

-- A NOLOGIN/NOINHERIT owner is the unforgeable write capability.  Public RPCs
-- validate and lock as postgres, then invoke narrowly granted SECURITY DEFINER
-- writers owned by this role.  Client sessions cannot become this role or call
-- the private writers.
do $$ begin
  if not exists (select 1 from pg_catalog.pg_roles where rolname = 'expense_currency_writer_20260911') then
    create role expense_currency_writer_20260911 nologin noinherit bypassrls;
  end if;
end $$;
grant expense_currency_writer_20260911 to postgres;
grant usage on schema public, private to expense_currency_writer_20260911;
grant create on schema private to expense_currency_writer_20260911;
grant select, insert, update, delete on public.expenses, public.expense_participants,
  public.expense_currency_ledger, public.expense_participant_minor,
  public.expense_currency_drafts, public.base_currency_change_reviews,
  public.base_currency_change_review_expenses, public.base_currency_change_review_participants,
  public.trips, private.currency_expense_idempotency, private.currency_draft_finalizations
  to expense_currency_writer_20260911;
grant select on public.currency_catalog, public.trip_members, public.schedules, public.places, public.profiles
  to expense_currency_writer_20260911;

drop function if exists private.currency_writer_active();

create function private.guard_currency_compatibility()
returns trigger language plpgsql security invoker set search_path = pg_catalog, public, private as $$
begin
  if tg_op = 'INSERT' then
    if current_user <> 'expense_currency_writer_20260911' then
      new.amount_base := round(new.total_amount * new.fx_rate, 2);
    end if;
  elsif (new.total_amount, new.currency, new.fx_rate, new.amount_base)
      is distinct from (old.total_amount, old.currency, old.fx_rate, old.amount_base) then
    if exists (select 1 from public.expense_currency_ledger where expense_id = old.id)
      and current_user <> 'expense_currency_writer_20260911' then
      raise exception 'expense_v2_rpc_required';
    end if;
    if current_user <> 'expense_currency_writer_20260911' then
      new.amount_base := round(new.total_amount * new.fx_rate, 2);
    end if;
  end if;
  return new;
end $$;
create trigger expense_currency_compatibility_guard
before insert or update of total_amount, currency, fx_rate, amount_base on public.expenses
for each row execute function private.guard_currency_compatibility();

create function private.guard_currency_participant()
returns trigger language plpgsql security invoker set search_path = pg_catalog, public, private as $$
declare parent_id uuid := case when tg_op = 'DELETE' then old.expense_id else new.expense_id end;
begin
  if exists (select 1 from public.expense_currency_ledger where expense_id = parent_id)
    and current_user <> 'expense_currency_writer_20260911' then
    if (tg_op = 'DELETE' and exists (select 1 from public.expenses where id = parent_id))
      or tg_op = 'INSERT'
      or (tg_op = 'UPDATE' and (new.amount, new.user_id, new.expense_id) is distinct from (old.amount, old.user_id, old.expense_id)) then
      raise exception 'expense_v2_rpc_required';
    end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger expense_currency_participant_guard
before insert or update or delete on public.expense_participants
for each row execute function private.guard_currency_participant();

create function private.delete_erased_currency_participants(p_subject_id uuid)
returns void language sql security definer set search_path = pg_catalog, public as $$
  delete from public.expense_participants where user_id = p_subject_id
$$;
alter function private.delete_erased_currency_participants(uuid) owner to expense_currency_writer_20260911;
revoke all on function private.delete_erased_currency_participants(uuid) from public, anon, authenticated, service_role;
grant execute on function private.delete_erased_currency_participants(uuid) to postgres;

create or replace function public.reconcile_account_erasure_expenses(p_subject_id uuid)
returns boolean language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if p_subject_id is null then raise exception 'subject_required'; end if;
  update public.expenses expense set paid_by=expense.created_by,updated_at=now()
    where expense.paid_by=p_subject_id and expense.created_by<>p_subject_id;
  delete from public.expenses expense where expense.created_by=p_subject_id;
  perform private.delete_erased_currency_participants(p_subject_id);
  return true;
end $$;
revoke all on function public.reconcile_account_erasure_expenses(uuid) from public, anon, authenticated;
grant execute on function public.reconcile_account_erasure_expenses(uuid) to service_role;

create function private.guard_trip_base_currency()
returns trigger language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if exists (select 1 from public.expenses where trip_id = old.id)
    or exists (select 1 from public.expense_currency_drafts where trip_id = old.id) then
    raise exception 'base_currency_review_required';
  end if;
  return new;
end $$;
alter function private.guard_trip_base_currency() owner to postgres;
create trigger trip_base_currency_review_guard
before update of base_currency on public.trips
for each row
when (new.base_currency is distinct from old.base_currency
  and current_user <> 'expense_currency_writer_20260911')
execute function private.guard_trip_base_currency();

create function private.validate_currency_provenance(
  p_original_currency text, p_base_currency text, p_fx_to_base numeric,
  p_fx_kind text, p_provider text, p_quoted_at timestamptz,
  p_rate_date date, p_fetched_at timestamptz, p_actor uuid
) returns void language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if p_fx_to_base is null or p_fx_to_base <= 0 or p_fx_kind = 'legacy_unknown' then
    raise exception 'expense_fx_invalid';
  end if;
  if p_original_currency = p_base_currency then
    if p_fx_to_base <> 1 or p_fx_kind <> 'same_currency'
      or p_provider is not null or p_quoted_at is not null or p_rate_date is not null or p_fetched_at is not null then
      raise exception 'expense_fx_provenance_invalid';
    end if;
  elsif p_fx_kind = 'reference' then
    if nullif(btrim(coalesce(p_provider,'')), '') is null or p_quoted_at is null
      or p_rate_date is null or p_fetched_at is null then
      raise exception 'expense_fx_provenance_invalid';
    end if;
  elsif p_fx_kind = 'manual_actual' then
    if p_actor is null or p_provider is not null or p_quoted_at is not null
      or p_rate_date is not null or p_fetched_at is not null then
      raise exception 'expense_fx_provenance_invalid';
    end if;
  else
    raise exception 'expense_fx_provenance_invalid';
  end if;
end $$;
revoke all on function private.validate_currency_provenance(text,text,numeric,text,text,timestamptz,date,timestamptz,uuid) from public, anon, authenticated;

create function private.write_expense_v2(
  p_trip_id uuid, p_schedule_id uuid, p_place_id uuid, p_title text,
  p_original_amount_minor bigint, p_original_currency text,
  p_base_amount_minor bigint, p_fx_to_base numeric, p_fx_kind text,
  p_provider text, p_quoted_at timestamptz, p_rate_date date, p_fetched_at timestamptz,
  p_paid_by uuid, p_expense_date date, p_memo text, p_usage_type text,
  p_participant_ids uuid[], p_participant_amounts_minor bigint[],
  p_actor uuid, p_idempotency_key text, p_payload jsonb
) returns uuid language plpgsql security definer set search_path = pg_catalog, public, private as $$
declare
  result_id uuid;
  original_exponent smallint;
  base_exponent smallint;
  i integer;
  participant_id uuid;
  existing private.currency_expense_idempotency%rowtype;
begin
  select * into existing from private.currency_expense_idempotency
    where created_by = p_actor and idempotency_key = p_idempotency_key;
  if found then
    if existing.payload is distinct from p_payload then raise exception 'idempotency_conflict'; end if;
    return existing.expense_id;
  end if;
  select exponent into original_exponent from public.currency_catalog where code = p_original_currency;
  select exponent into base_exponent from public.currency_catalog where code = (select base_currency from public.trips where id=p_trip_id);
  insert into public.expenses(trip_id,schedule_id,place_id,title,total_amount,currency,fx_rate,amount_base,
    paid_by,split_type,expense_date,memo,usage_type,settlement_status,created_by,visibility)
  values (p_trip_id,p_schedule_id,p_place_id,p_title,
    p_original_amount_minor::numeric / power(10::numeric,original_exponent),p_original_currency,p_fx_to_base,
    p_base_amount_minor::numeric / power(10::numeric,base_exponent),p_paid_by,'equal',p_expense_date,
    p_memo,p_usage_type,'unsplit',p_actor,'trip') returning id into result_id;
  for i in 1..cardinality(p_participant_ids) loop
    insert into public.expense_participants(expense_id,user_id,amount,is_settled)
      values(result_id,p_participant_ids[i],p_participant_amounts_minor[i]::numeric / power(10::numeric,base_exponent),false)
      returning id into participant_id;
    insert into public.expense_participant_minor(expense_participant_id,amount_minor)
      values(participant_id,p_participant_amounts_minor[i]);
  end loop;
  insert into public.expense_currency_ledger(expense_id,original_amount_minor,original_currency,
    base_amount_minor,base_currency,fx_to_base,fx_kind,provider,quoted_at,rate_date,fetched_at,confirmed_by)
  values(result_id,p_original_amount_minor,p_original_currency,p_base_amount_minor,
    (select base_currency from public.trips where id=p_trip_id),p_fx_to_base,p_fx_kind,p_provider,
    p_quoted_at,p_rate_date,p_fetched_at,case when p_fx_kind='manual_actual' then p_actor else null end);
  insert into private.currency_expense_idempotency values(p_actor,p_idempotency_key,result_id,p_payload);
  return result_id;
end $$;
alter function private.write_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],uuid,text,jsonb) owner to expense_currency_writer_20260911;
revoke all on function private.write_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],uuid,text,jsonb) from public, anon, authenticated;
grant execute on function private.write_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],uuid,text,jsonb) to postgres;

create function public.create_expense_v2(
  p_trip_id uuid, p_schedule_id uuid, p_place_id uuid, p_title text,
  p_original_amount_minor bigint, p_original_currency text,
  p_base_amount_minor bigint, p_fx_to_base numeric, p_fx_kind text,
  p_provider text, p_quoted_at timestamptz, p_rate_date date, p_fetched_at timestamptz,
  p_paid_by uuid, p_expense_date date, p_memo text, p_usage_type text,
  p_participant_ids uuid[], p_participant_amounts_minor bigint[], p_idempotency_key text
) returns uuid language plpgsql security definer set search_path = pg_catalog, public, private as $$
declare
  actor uuid := auth.uid();
  trip_row public.trips%rowtype;
  actor_role text;
  original_exponent smallint;
  base_exponent smallint;
  expected_base bigint;
  member_id uuid;
  payload jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'idempotency_key_invalid'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(actor::text || ':expense-v2:' || p_idempotency_key, 0));
  select * into trip_row from public.trips where id=p_trip_id for key share;
  if not found then raise exception 'expense_create_denied'; end if;
  if p_schedule_id is not null then
    perform 1 from public.schedules where id=p_schedule_id and trip_id=p_trip_id for key share;
    if not found then raise exception 'schedule_trip_mismatch'; end if;
  end if;
  if p_place_id is not null then
    perform 1 from public.places where id=p_place_id and trip_id=p_trip_id for key share;
    if not found then raise exception 'place_trip_mismatch'; end if;
  end if;
  select member.role::text into actor_role from public.trip_members member
    where member.trip_id=p_trip_id and member.user_id=actor and member.status='accepted' for key share;
  if not found or actor_role not in ('owner','editor') then raise exception 'expense_create_denied'; end if;
  if p_original_amount_minor is null or p_original_amount_minor < 0 or p_base_amount_minor is null or p_base_amount_minor < 0 then raise exception 'expense_amount_invalid'; end if;
  select exponent into original_exponent from public.currency_catalog where code=p_original_currency and active;
  if not found then raise exception 'expense_currency_invalid'; end if;
  select exponent into base_exponent from public.currency_catalog where code=trip_row.base_currency and active;
  if not found then raise exception 'expense_base_currency_invalid'; end if;
  perform private.validate_currency_provenance(p_original_currency,trip_row.base_currency,p_fx_to_base,p_fx_kind,p_provider,p_quoted_at,p_rate_date,p_fetched_at,actor);
  expected_base := round(p_original_amount_minor::numeric * p_fx_to_base * power(10::numeric,base_exponent-original_exponent))::bigint;
  if expected_base <> p_base_amount_minor then raise exception 'expense_base_amount_mismatch'; end if;
  if p_usage_type not in ('shared','individual') or p_usage_type = 'private' then raise exception 'expense_usage_type_invalid'; end if;
  if cardinality(p_participant_ids) is null or cardinality(p_participant_ids)=0
    or cardinality(p_participant_ids) <> cardinality(p_participant_amounts_minor)
    or (select count(distinct x) from unnest(p_participant_ids)x) <> cardinality(p_participant_ids)
    or exists(select 1 from unnest(p_participant_amounts_minor)x where x<0)
    or (select coalesce(sum(x),0) from unnest(p_participant_amounts_minor)x) <> p_base_amount_minor then
    raise exception 'expense_participants_invalid';
  end if;
  for member_id in select x from unnest(array_append(p_participant_ids,p_paid_by))x order by x loop
    perform 1 from public.trip_members where trip_id=p_trip_id and user_id=member_id and status='accepted' for key share;
    if not found then raise exception 'expense_participant_not_accepted_member'; end if;
  end loop;
  payload := jsonb_build_object('trip',p_trip_id,'schedule',p_schedule_id,'place',p_place_id,'title',p_title,
    'originalMinor',p_original_amount_minor,'originalCurrency',p_original_currency,'baseMinor',p_base_amount_minor,
    'fx',p_fx_to_base,'kind',p_fx_kind,'provider',p_provider,'quoted',p_quoted_at,'rateDate',p_rate_date,
    'fetched',p_fetched_at,'paidBy',p_paid_by,'date',p_expense_date,'memo',p_memo,'usage',p_usage_type,
    'participants',p_participant_ids,'amounts',p_participant_amounts_minor);
  return private.write_expense_v2(p_trip_id,p_schedule_id,p_place_id,p_title,p_original_amount_minor,
    p_original_currency,p_base_amount_minor,p_fx_to_base,p_fx_kind,p_provider,p_quoted_at,p_rate_date,p_fetched_at,
    p_paid_by,p_expense_date,p_memo,p_usage_type,p_participant_ids,p_participant_amounts_minor,actor,p_idempotency_key,payload);
end $$;

create function public.save_expense_currency_draft(
  p_trip_id uuid,p_schedule_id uuid,p_place_id uuid,p_title text,p_original_amount_minor bigint,
  p_original_currency text,p_paid_by uuid,p_expense_date date,p_memo text,p_usage_type text,
  p_participant_ids uuid[],p_idempotency_key text
) returns uuid language plpgsql security definer set search_path = pg_catalog, public as $$
declare actor uuid:=auth.uid(); result_id uuid; existing public.expense_currency_drafts%rowtype; member_id uuid; actor_role text;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'idempotency_key_invalid'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(actor::text || ':expense-draft:' || p_idempotency_key, 0));
  perform 1 from public.trips where id=p_trip_id for key share;
  if not found then raise exception 'expense_draft_denied'; end if;
  if p_schedule_id is not null then
    perform 1 from public.schedules where id=p_schedule_id and trip_id=p_trip_id for key share;
    if not found then raise exception 'schedule_trip_mismatch'; end if;
  end if;
  if p_place_id is not null then
    perform 1 from public.places where id=p_place_id and trip_id=p_trip_id for key share;
    if not found then raise exception 'place_trip_mismatch'; end if;
  end if;
  select member.role::text into actor_role from public.trip_members member
    where member.trip_id=p_trip_id and member.user_id=actor and member.status='accepted' for key share;
  if not found or actor_role not in ('owner','editor') then raise exception 'expense_draft_denied'; end if;
  if p_original_amount_minor is null or p_original_amount_minor<0 or not exists(select 1 from public.currency_catalog where code=p_original_currency and active) then raise exception 'expense_draft_invalid'; end if;
  if p_usage_type not in ('shared','individual') or cardinality(p_participant_ids) is null or cardinality(p_participant_ids)=0
    or (select count(distinct x) from unnest(p_participant_ids)x)<>cardinality(p_participant_ids) then raise exception 'expense_draft_invalid'; end if;
  for member_id in select x from unnest(array_append(p_participant_ids,p_paid_by))x order by x loop
    perform 1 from public.trip_members where trip_id=p_trip_id and user_id=member_id and status='accepted' for key share;
    if not found then raise exception 'expense_participant_not_accepted_member'; end if;
  end loop;
  select * into existing from public.expense_currency_drafts where created_by=actor and idempotency_key=p_idempotency_key;
  if found then
    if (existing.trip_id,existing.schedule_id,existing.place_id,existing.title,existing.total_amount_minor,existing.currency,existing.paid_by,existing.expense_date,existing.memo,existing.usage_type,existing.participant_ids)
      is distinct from (p_trip_id,p_schedule_id,p_place_id,p_title,p_original_amount_minor,p_original_currency,p_paid_by,p_expense_date,p_memo,p_usage_type,p_participant_ids) then raise exception 'idempotency_conflict'; end if;
    return existing.id;
  end if;
  insert into public.expense_currency_drafts(trip_id,schedule_id,place_id,title,total_amount_minor,currency,paid_by,expense_date,memo,usage_type,participant_ids,created_by,idempotency_key)
  values(p_trip_id,p_schedule_id,p_place_id,p_title,p_original_amount_minor,p_original_currency,p_paid_by,p_expense_date,p_memo,p_usage_type,p_participant_ids,actor,p_idempotency_key)
  returning id into result_id;
  return result_id;
end $$;

create function private.delete_finalized_draft(p_draft_id uuid,p_expense_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public,private as $$
begin
  insert into private.currency_draft_finalizations values(p_draft_id,p_expense_id) on conflict do nothing;
  delete from public.expense_currency_drafts where id=p_draft_id;
end $$;
alter function private.delete_finalized_draft(uuid,uuid) owner to expense_currency_writer_20260911;
revoke all on function private.delete_finalized_draft(uuid,uuid) from public,anon,authenticated;
grant execute on function private.delete_finalized_draft(uuid,uuid) to postgres;

create function public.finalize_expense_currency_draft(
  p_draft_id uuid,p_base_amount_minor bigint,p_fx_to_base numeric,p_fx_kind text,p_provider text,
  p_quoted_at timestamptz,p_rate_date date,p_fetched_at timestamptz,p_participant_amounts_minor bigint[]
) returns uuid language plpgsql security definer set search_path=pg_catalog,public,private as $$
declare
  actor uuid:=auth.uid();
  draft_probe public.expense_currency_drafts%rowtype;
  draft public.expense_currency_drafts%rowtype;
  result_id uuid;
  target_trip_id uuid;
  actor_role text;
  member_id uuid;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  select finalized.expense_id,expense.trip_id into result_id,target_trip_id
  from private.currency_draft_finalizations finalized
  join public.expenses expense on expense.id=finalized.expense_id
  where finalized.draft_id=p_draft_id and expense.created_by=actor;
  if not found then
    select * into draft_probe from public.expense_currency_drafts where id=p_draft_id;
    if not found then raise exception 'expense_draft_not_found'; end if;
    if draft_probe.created_by is distinct from actor then raise exception 'expense_draft_denied'; end if;
    target_trip_id:=draft_probe.trip_id;
  end if;
  perform 1 from public.trips where id=target_trip_id for key share;
  if not found then raise exception 'expense_draft_denied'; end if;
  if result_id is null then
    if draft_probe.schedule_id is not null then
      perform 1 from public.schedules where id=draft_probe.schedule_id and trip_id=target_trip_id for key share;
      if not found then raise exception 'expense_draft_denied'; end if;
    end if;
    if draft_probe.place_id is not null then
      perform 1 from public.places where id=draft_probe.place_id and trip_id=target_trip_id for key share;
      if not found then raise exception 'expense_draft_denied'; end if;
    end if;
  end if;
  select member.role::text into actor_role from public.trip_members member
    where member.trip_id=target_trip_id and member.user_id=actor and member.status='accepted' for key share;
  if not found or actor_role not in ('owner','editor') then raise exception 'expense_draft_denied'; end if;
  if result_id is not null then return result_id; end if;
  for member_id in select x from unnest(array_append(draft_probe.participant_ids,draft_probe.paid_by)) x order by x loop
    perform 1 from public.trip_members member where member.trip_id=target_trip_id
      and member.user_id=member_id and member.status='accepted' for key share;
    if not found then raise exception 'expense_participant_not_accepted_member'; end if;
  end loop;
  select * into draft from public.expense_currency_drafts where id=p_draft_id for update;
  if not found then
    select finalized.expense_id into result_id
    from private.currency_draft_finalizations finalized
    join public.expenses expense on expense.id=finalized.expense_id
    where finalized.draft_id=p_draft_id and expense.created_by=actor and expense.trip_id=target_trip_id;
    if found then return result_id; end if;
    raise exception 'expense_draft_not_found';
  end if;
  if draft is distinct from draft_probe then raise exception 'expense_draft_stale'; end if;
  result_id := public.create_expense_v2(draft.trip_id,draft.schedule_id,draft.place_id,draft.title,draft.total_amount_minor,
    draft.currency,p_base_amount_minor,p_fx_to_base,p_fx_kind,p_provider,p_quoted_at,p_rate_date,p_fetched_at,
    draft.paid_by,draft.expense_date,draft.memo,draft.usage_type,draft.participant_ids,p_participant_amounts_minor,draft.idempotency_key);
  perform private.delete_finalized_draft(p_draft_id,result_id);
  return result_id;
end $$;

create function public.trip_currency_summary(p_trip_id uuid)
returns table(base_currency text,confirmed_total_minor bigint,draft_count bigint,is_complete boolean)
language plpgsql stable security definer set search_path=pg_catalog,public as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.is_trip_member(p_trip_id) then raise exception 'trip_not_found'; end if;
  return query select t.base_currency,coalesce(sum(l.base_amount_minor),0)::bigint,
    (select count(*) from public.expense_currency_drafts d where d.trip_id=t.id)::bigint,
    not exists(select 1 from public.expense_currency_drafts d where d.trip_id=t.id)
    and not exists(
      select 1 from public.expenses summary_expense
      left join public.expense_currency_ledger summary_ledger
        on summary_ledger.expense_id=summary_expense.id
      where summary_expense.trip_id=t.id and summary_expense.visibility='trip'
        and (summary_ledger.expense_id is null
          or summary_ledger.base_currency<>t.base_currency
          or not exists(
            select 1 from public.expense_participants summary_participant
            where summary_participant.expense_id=summary_expense.id
          )
          or exists(
            select 1 from public.expense_participants summary_participant
            left join public.expense_participant_minor summary_minor
              on summary_minor.expense_participant_id=summary_participant.id
            where summary_participant.expense_id=summary_expense.id
              and summary_minor.expense_participant_id is null
          )
          or summary_ledger.base_amount_minor<>(
            select coalesce(sum(summary_minor.amount_minor),0)::bigint
            from public.expense_participants summary_participant
            join public.expense_participant_minor summary_minor
              on summary_minor.expense_participant_id=summary_participant.id
            where summary_participant.expense_id=summary_expense.id
          ))
    )
  from public.trips t
  left join public.expenses e on e.trip_id=t.id and e.visibility='trip'
  left join public.expense_currency_ledger l on l.expense_id=e.id
  where t.id=p_trip_id group by t.id;
end $$;

create function private.write_expense_v2_update(
 p_expense_id uuid,p_original_amount_minor bigint,p_original_currency text,p_base_amount_minor bigint,p_fx_to_base numeric,
 p_fx_kind text,p_provider text,p_quoted_at timestamptz,p_rate_date date,p_fetched_at timestamptz,
 p_participant_ids uuid[],p_participant_amounts_minor bigint[],p_actor uuid
) returns uuid language plpgsql security definer set search_path=pg_catalog,public,private as $$
declare oe smallint; be smallint; i int; pid uuid;
begin
 select exponent into oe from public.currency_catalog where code=p_original_currency;
 select c.exponent into be from public.expenses e join public.trips t on t.id=e.trip_id join public.currency_catalog c on c.code=t.base_currency where e.id=p_expense_id;
 update public.expenses set total_amount=p_original_amount_minor::numeric/power(10::numeric,oe),currency=p_original_currency,
   fx_rate=p_fx_to_base,amount_base=p_base_amount_minor::numeric/power(10::numeric,be),updated_at=now() where id=p_expense_id;
 delete from public.expense_participants where expense_id=p_expense_id;
 for i in 1..cardinality(p_participant_ids) loop
   insert into public.expense_participants(expense_id,user_id,amount,is_settled)
   values(p_expense_id,p_participant_ids[i],p_participant_amounts_minor[i]::numeric/power(10::numeric,be),false) returning id into pid;
   insert into public.expense_participant_minor values(pid,p_participant_amounts_minor[i]);
 end loop;
 update public.expense_currency_ledger set original_amount_minor=p_original_amount_minor,original_currency=p_original_currency,
   base_amount_minor=p_base_amount_minor,base_currency=(select t.base_currency from public.expenses e join public.trips t on t.id=e.trip_id where e.id=p_expense_id),
   fx_to_base=p_fx_to_base,fx_kind=p_fx_kind,provider=p_provider,quoted_at=p_quoted_at,rate_date=p_rate_date,fetched_at=p_fetched_at,
   confirmed_by=case when p_fx_kind='manual_actual' then p_actor else null end,confirmed_at=now() where expense_id=p_expense_id;
 return p_expense_id;
end $$;
alter function private.write_expense_v2_update(uuid,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid[],bigint[],uuid) owner to expense_currency_writer_20260911;
revoke all on function private.write_expense_v2_update(uuid,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid[],bigint[],uuid) from public,anon,authenticated;
grant execute on function private.write_expense_v2_update(uuid,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid[],bigint[],uuid) to postgres;

create function public.update_expense_v2_amounts(
 p_expense_id uuid,p_original_amount_minor bigint,p_original_currency text,p_base_amount_minor bigint,p_fx_to_base numeric,
 p_fx_kind text,p_provider text,p_quoted_at timestamptz,p_rate_date date,p_fetched_at timestamptz,
 p_participant_ids uuid[],p_participant_amounts_minor bigint[]
) returns uuid language plpgsql security definer set search_path=pg_catalog,public,private as $$
declare
 actor uuid:=auth.uid(); trip_row public.trips%rowtype; target_trip_id uuid;
 actor_role text; oe smallint; be smallint; member_id uuid;
begin
 if actor is null then raise exception 'expense_update_denied'; end if;
 select e.trip_id into target_trip_id from public.expenses e where e.id=p_expense_id;
 if not found then raise exception 'expense_update_denied'; end if;
 select * into trip_row from public.trips where id=target_trip_id for key share;
 if not found then raise exception 'expense_update_denied'; end if;
 select member.role::text into actor_role from public.trip_members member
   where member.trip_id=target_trip_id and member.user_id=actor and member.status='accepted' for key share;
 if not found or actor_role not in ('owner','editor') then raise exception 'expense_update_denied'; end if;
 for member_id in select x from unnest(p_participant_ids)x order by x loop
   perform 1 from public.trip_members member where member.trip_id=target_trip_id
     and member.user_id=member_id and member.status='accepted' for key share;
   if not found then raise exception 'expense_participant_not_accepted_member'; end if;
 end loop;
 perform 1 from public.expenses e where e.id=p_expense_id and e.trip_id=target_trip_id for update;
 if not found then raise exception 'expense_update_denied'; end if;
 if not exists(select 1 from public.expense_currency_ledger where expense_id=p_expense_id) then raise exception 'expense_v2_required'; end if;
 select exponent into oe from public.currency_catalog where code=p_original_currency and active;
 select exponent into be from public.currency_catalog where code=trip_row.base_currency and active;
 perform private.validate_currency_provenance(p_original_currency,trip_row.base_currency,p_fx_to_base,p_fx_kind,p_provider,p_quoted_at,p_rate_date,p_fetched_at,actor);
 if p_original_amount_minor<0 or p_base_amount_minor<0 or round(p_original_amount_minor::numeric*p_fx_to_base*power(10::numeric,be-oe))::bigint<>p_base_amount_minor
   or cardinality(p_participant_ids) is null or cardinality(p_participant_ids)<>cardinality(p_participant_amounts_minor)
   or (select count(distinct x) from unnest(p_participant_ids)x)<>cardinality(p_participant_ids)
   or (select sum(x) from unnest(p_participant_amounts_minor)x)<>p_base_amount_minor then raise exception 'expense_amounts_invalid'; end if;
 return private.write_expense_v2_update(p_expense_id,p_original_amount_minor,p_original_currency,p_base_amount_minor,p_fx_to_base,
   p_fx_kind,p_provider,p_quoted_at,p_rate_date,p_fetched_at,p_participant_ids,p_participant_amounts_minor,actor);
end $$;

create function private.write_currency_review(
 p_trip_id uuid,p_old_base text,p_new_base text,p_status text,p_actor uuid,p_expense_count bigint,p_draft_count bigint
) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare rid uuid; begin
 insert into public.base_currency_change_reviews(trip_id,old_base_currency,new_base_currency,status,created_by,expense_count,draft_count)
 values(p_trip_id,p_old_base,p_new_base,p_status,p_actor,p_expense_count,p_draft_count) returning id into rid; return rid; end $$;
alter function private.write_currency_review(uuid,text,text,text,uuid,bigint,bigint) owner to expense_currency_writer_20260911;
revoke all on function private.write_currency_review(uuid,text,text,text,uuid,bigint,bigint) from public,anon,authenticated;
grant execute on function private.write_currency_review(uuid,text,text,text,uuid,bigint,bigint) to postgres;

create function private.write_currency_review_expense(
 p_review_id uuid,p_expense_id uuid,p_original_amount_minor bigint,p_original_currency text,p_old_base_amount_minor bigint,p_new_base_amount_minor bigint,
 p_old_fx numeric,p_new_fx numeric,p_old_kind text,p_new_kind text,p_old_provider text,p_new_provider text,
 p_old_quoted timestamptz,p_new_quoted timestamptz,p_old_date date,p_new_date date,p_old_fetched timestamptz,p_new_fetched timestamptz,p_snapshot jsonb
) returns void language sql security definer set search_path=pg_catalog,public as $$
 insert into public.base_currency_change_review_expenses values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19)
$$;
alter function private.write_currency_review_expense(uuid,uuid,bigint,text,bigint,bigint,numeric,numeric,text,text,text,text,timestamptz,timestamptz,date,date,timestamptz,timestamptz,jsonb) owner to expense_currency_writer_20260911;
revoke all on function private.write_currency_review_expense(uuid,uuid,bigint,text,bigint,bigint,numeric,numeric,text,text,text,text,timestamptz,timestamptz,date,date,timestamptz,timestamptz,jsonb) from public,anon,authenticated;
grant execute on function private.write_currency_review_expense(uuid,uuid,bigint,text,bigint,bigint,numeric,numeric,text,text,text,text,timestamptz,timestamptz,date,date,timestamptz,timestamptz,jsonb) to postgres;

create function private.write_currency_review_participant(uuid,uuid,uuid,bigint,bigint,jsonb)
returns void language sql security definer set search_path=pg_catalog,public as $$
 insert into public.base_currency_change_review_participants values($1,$2,$3,$4,$5,$6)
$$;
alter function private.write_currency_review_participant(uuid,uuid,uuid,bigint,bigint,jsonb) owner to expense_currency_writer_20260911;
revoke all on function private.write_currency_review_participant(uuid,uuid,uuid,bigint,bigint,jsonb) from public,anon,authenticated;
grant execute on function private.write_currency_review_participant(uuid,uuid,uuid,bigint,bigint,jsonb) to postgres;

create function public.preview_trip_base_currency_change(p_trip_id uuid,p_new_base_currency text,p_rates jsonb)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,private as $$
declare
 actor uuid:=auth.uid(); trip_row public.trips%rowtype; expense_row public.expenses%rowtype; l public.expense_currency_ledger%rowtype;
 r jsonb; rid uuid; status text:='pending'; new_exp bigint; new_minor bigint; old_total bigint;
 p record; quota numeric; floor_sum bigint; remaining bigint; rank_no bigint; canonical_equal boolean;
 actor_role text; participant_snapshot jsonb;
 expected_keys text[]; supplied_keys text[]; new_expnt smallint; old_expnt smallint; expense_count bigint; draft_count bigint;
begin
 if actor is null then raise exception 'not_authenticated'; end if;
 select * into trip_row from public.trips where id=p_trip_id for update;
 if not found then raise exception 'base_currency_review_denied'; end if;
 select member.role::text into actor_role from public.trip_members member
   where member.trip_id=p_trip_id and member.user_id=actor and member.status='accepted' for key share;
 if not found or actor_role is distinct from 'owner' then raise exception 'base_currency_review_denied'; end if;
 if p_new_base_currency=trip_row.base_currency or not exists(select 1 from public.currency_catalog where code=p_new_base_currency and active) then raise exception 'base_currency_invalid'; end if;
 if p_rates is null or jsonb_typeof(p_rates)<>'object' then raise exception 'base_currency_rates_invalid'; end if;
 if exists(select 1 from public.expenses where trip_id=p_trip_id and visibility='private' and created_by is distinct from actor) then
   raise exception 'base_currency_review_private_history';
 end if;
 perform 1 from public.expenses where trip_id=p_trip_id order by id for update;
 perform 1 from public.expense_participants ep join public.expenses ex on ex.id=ep.expense_id where ex.trip_id=p_trip_id order by ep.id for update of ep;
 select count(*) into expense_count from public.expenses where trip_id=p_trip_id;
 select count(*) into draft_count from public.expense_currency_drafts where trip_id=p_trip_id;
 select coalesce(array_agg(distinct ledger_item.original_currency order by ledger_item.original_currency),'{}') into expected_keys from public.expense_currency_ledger ledger_item join public.expenses expense_item on expense_item.id=ledger_item.expense_id where expense_item.trip_id=p_trip_id;
 select coalesce(array_agg(key order by key),'{}') into supplied_keys from jsonb_object_keys(p_rates) key;
 if expected_keys is distinct from supplied_keys then raise exception 'base_currency_rates_invalid'; end if;
 if exists(select 1 from public.expenses expense_item where expense_item.trip_id=p_trip_id and not exists(select 1 from public.expense_currency_ledger ledger_item where ledger_item.expense_id=expense_item.id)) then status:='needs_manual_review'; end if;
 rid:=private.write_currency_review(p_trip_id,trip_row.base_currency,p_new_base_currency,status,actor,expense_count,draft_count);
 select exponent into new_expnt from public.currency_catalog where code=p_new_base_currency;
 for expense_row in select * from public.expenses where trip_id=p_trip_id order by id loop
   select coalesce(jsonb_agg(ep.id order by ep.id),'[]'::jsonb) into participant_snapshot
     from public.expense_participants ep where ep.expense_id=expense_row.id;
   select * into l from public.expense_currency_ledger where expense_id=expense_row.id;
   if not found then
     perform private.write_currency_review_expense(rid,expense_row.id,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,
       to_jsonb(expense_row)||jsonb_build_object('_participant_ids',participant_snapshot));
     continue;
   end if;
   r:=p_rates->l.original_currency;
   if jsonb_typeof(r)<>'object' or (select count(*) from jsonb_object_keys(r))<>6
     or not r ?& array['fx_to_new_base','fx_kind','provider','quoted_at','rate_date','fetched_at'] then raise exception 'base_currency_rates_invalid'; end if;
   begin
     perform private.validate_currency_provenance(l.original_currency,p_new_base_currency,(r->>'fx_to_new_base')::numeric,r->>'fx_kind',r->>'provider',(r->>'quoted_at')::timestamptz,(r->>'rate_date')::date,(r->>'fetched_at')::timestamptz,actor);
   exception when others then raise exception 'base_currency_rates_invalid'; end;
   select exponent into old_expnt from public.currency_catalog where code=l.original_currency;
   new_minor:=round(l.original_amount_minor::numeric*(r->>'fx_to_new_base')::numeric*power(10::numeric,new_expnt-old_expnt))::bigint;
   perform private.write_currency_review_expense(rid,expense_row.id,l.original_amount_minor,l.original_currency,l.base_amount_minor,new_minor,l.fx_to_base,(r->>'fx_to_new_base')::numeric,l.fx_kind,r->>'fx_kind',l.provider,r->>'provider',l.quoted_at,(r->>'quoted_at')::timestamptz,l.rate_date,(r->>'rate_date')::date,l.fetched_at,(r->>'fetched_at')::timestamptz,
     to_jsonb(expense_row)||jsonb_build_object('_ledger',to_jsonb(l),'_participant_ids',participant_snapshot));
   select coalesce(sum(m.amount_minor),0), count(*)>0 and max(m.amount_minor)-min(m.amount_minor)<=1
     into old_total,canonical_equal from public.expense_participants ep join public.expense_participant_minor m on m.expense_participant_id=ep.id where ep.expense_id=expense_row.id;
   if old_total<>l.base_amount_minor then raise exception 'expense_minor_sum_invalid'; end if;
   floor_sum:=0;
   for p in select ep.*,m.amount_minor from public.expense_participants ep join public.expense_participant_minor m on m.expense_participant_id=ep.id where ep.expense_id=expense_row.id order by ep.user_id loop
     if canonical_equal then quota:=new_minor::numeric/(select count(*) from public.expense_participants where expense_id=expense_row.id);
     elsif old_total=0 then quota:=0;
     else quota:=new_minor::numeric*p.amount_minor/old_total; end if;
     floor_sum:=floor_sum+floor(quota)::bigint;
   end loop;
   remaining:=new_minor-floor_sum;
   for p in
     select ep.*,m.amount_minor,
       row_number() over(order by case when canonical_equal then 0::numeric else (new_minor::numeric*m.amount_minor/nullif(old_total,0))-floor(new_minor::numeric*m.amount_minor/nullif(old_total,0)) end desc,ep.user_id) rn,
       case when canonical_equal then floor(new_minor::numeric/count(*) over())::bigint
         when old_total=0 then 0 else floor(new_minor::numeric*m.amount_minor/old_total)::bigint end base_share
     from public.expense_participants ep join public.expense_participant_minor m on m.expense_participant_id=ep.id where ep.expense_id=expense_row.id
   loop
     perform private.write_currency_review_participant(rid,p.id,p.user_id,p.amount_minor,p.base_share+case when p.rn<=remaining then 1 else 0 end,to_jsonb(p)-'rn'-'base_share'-'amount_minor');
   end loop;
 end loop;
 return rid;
end $$;

create function private.apply_currency_review_rows(p_review_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public,private as $$
declare rv public.base_currency_change_reviews%rowtype; er record; pr record; be smallint;
begin
 select * into rv from public.base_currency_change_reviews where id=p_review_id;
 select exponent into be from public.currency_catalog where code=rv.new_base_currency;
 update public.trips set base_currency=rv.new_base_currency,updated_at=now() where id=rv.trip_id;
 for er in select * from public.base_currency_change_review_expenses where review_id=p_review_id order by expense_id loop
   update public.expense_currency_ledger set base_amount_minor=er.new_base_amount_minor,base_currency=rv.new_base_currency,
     fx_to_base=er.new_fx_to_base,fx_kind=er.new_fx_kind,provider=er.new_provider,quoted_at=er.new_quoted_at,
     rate_date=er.new_rate_date,fetched_at=er.new_fetched_at,confirmed_by=case when er.new_fx_kind='manual_actual' then rv.created_by else null end,confirmed_at=now()
   where expense_id=er.expense_id;
   update public.expenses set fx_rate=er.new_fx_to_base,amount_base=er.new_base_amount_minor::numeric/power(10::numeric,be),updated_at=now() where id=er.expense_id;
 end loop;
 for pr in select * from public.base_currency_change_review_participants where review_id=p_review_id order by expense_participant_id loop
   update public.expense_participant_minor set amount_minor=pr.new_amount_minor where expense_participant_id=pr.expense_participant_id;
   update public.expense_participants set amount=pr.new_amount_minor::numeric/power(10::numeric,be) where id=pr.expense_participant_id;
 end loop;
 update public.base_currency_change_reviews set status='applied',applied_at=now() where id=p_review_id;
end $$;
alter function private.apply_currency_review_rows(uuid) owner to expense_currency_writer_20260911;
revoke all on function private.apply_currency_review_rows(uuid) from public,anon,authenticated;
grant execute on function private.apply_currency_review_rows(uuid) to postgres;

create function public.apply_trip_base_currency_change(p_review_id uuid)
returns boolean language plpgsql security definer set search_path=pg_catalog,public,private as $$
declare actor uuid:=auth.uid(); rv public.base_currency_change_reviews%rowtype; e record; p record; target_trip_id uuid; actor_role text;
begin
 if actor is null then raise exception 'not_authenticated'; end if;
 select trip_id into target_trip_id from public.base_currency_change_reviews
   where id=p_review_id and created_by=actor;
 if not found then raise exception 'base_currency_review_denied'; end if;
 perform 1 from public.trips where id=target_trip_id for update;
 if not found then raise exception 'base_currency_review_denied'; end if;
 select member.role::text into actor_role from public.trip_members member
   where member.trip_id=target_trip_id and member.user_id=actor and member.status='accepted' for key share;
 if not found or actor_role is distinct from 'owner' then raise exception 'base_currency_review_denied'; end if;
 select * into rv from public.base_currency_change_reviews where id=p_review_id for update;
 if not found or rv.trip_id is distinct from target_trip_id or rv.created_by is distinct from actor then raise exception 'base_currency_review_denied'; end if;
 if rv.status='applied' then return true; end if;
 if rv.status='needs_manual_review' then raise exception 'base_currency_review_needs_manual_review'; end if;
 perform 1 from public.expenses where trip_id=rv.trip_id order by id for update;
 perform 1 from public.expense_participants ep join public.expenses ex on ex.id=ep.expense_id where ex.trip_id=rv.trip_id order by ep.id for update of ep;
 if (select base_currency from public.trips where id=rv.trip_id)<>rv.old_base_currency
   or (select count(*) from public.expenses where trip_id=rv.trip_id)<>rv.expense_count
   or (select count(*) from public.expense_currency_drafts where trip_id=rv.trip_id)<>rv.draft_count
   or rv.draft_count<>0
   or (select count(*) from public.base_currency_change_review_expenses where review_id=rv.id)<>rv.expense_count then raise exception 'base_currency_review_stale'; end if;
 for e in select re.*,ex from public.base_currency_change_review_expenses re join public.expenses ex on ex.id=re.expense_id where re.review_id=rv.id loop
   if to_jsonb(e.ex) is distinct from (e.expense_snapshot-'_ledger'-'_participant_ids')
     or coalesce((select jsonb_agg(ep.id order by ep.id) from public.expense_participants ep where ep.expense_id=e.expense_id),'[]'::jsonb)
       is distinct from e.expense_snapshot->'_participant_ids'
     or not exists(select 1 from public.expense_currency_ledger l where l.expense_id=e.expense_id and to_jsonb(l)=e.expense_snapshot->'_ledger') then raise exception 'base_currency_review_stale'; end if;
 end loop;
 for p in select rp.*,ep,m.amount_minor current_minor from public.base_currency_change_review_participants rp
   join public.expense_participants ep on ep.id=rp.expense_participant_id
   join public.expense_participant_minor m on m.expense_participant_id=ep.id where rp.review_id=rv.id loop
   if to_jsonb(p.ep) is distinct from p.participant_snapshot or p.current_minor<>p.old_amount_minor then raise exception 'base_currency_review_stale'; end if;
 end loop;
 perform private.apply_currency_review_rows(rv.id);
 return true;
end $$;

alter table public.expense_currency_ledger enable row level security;
alter table public.expense_participant_minor enable row level security;
alter table public.expense_currency_drafts enable row level security;
alter table public.base_currency_change_reviews enable row level security;
alter table public.base_currency_change_review_expenses enable row level security;
alter table public.base_currency_change_review_participants enable row level security;

create policy currency_ledger_read on public.expense_currency_ledger for select to authenticated using (private.expense_read_access(expense_id));
create policy participant_minor_read on public.expense_participant_minor for select to authenticated using (private.expense_read_access((select expense_id from public.expense_participants where id=expense_participant_id)));
create policy currency_drafts_read on public.expense_currency_drafts for select to authenticated using (public.is_trip_member(trip_id) and created_by=auth.uid());
create policy currency_reviews_owner_read on public.base_currency_change_reviews for select to authenticated using (created_by=auth.uid() and public.trip_role(trip_id)='owner');
create policy currency_review_expenses_owner_read on public.base_currency_change_review_expenses for select to authenticated using (exists(select 1 from public.base_currency_change_reviews r where r.id=review_id and r.created_by=auth.uid() and public.trip_role(r.trip_id)='owner'));
create policy currency_review_participants_owner_read on public.base_currency_change_review_participants for select to authenticated using (exists(select 1 from public.base_currency_change_reviews r where r.id=review_id and r.created_by=auth.uid() and public.trip_role(r.trip_id)='owner'));

revoke all on public.expense_currency_ledger,public.expense_participant_minor,public.expense_currency_drafts,
 public.base_currency_change_reviews,public.base_currency_change_review_expenses,public.base_currency_change_review_participants from public,anon,authenticated;
grant select on public.expense_currency_ledger,public.expense_participant_minor,public.expense_currency_drafts,
 public.base_currency_change_reviews,public.base_currency_change_review_expenses,public.base_currency_change_review_participants to authenticated;
grant all on public.expense_currency_ledger,public.expense_participant_minor,public.expense_currency_drafts,
 public.base_currency_change_reviews,public.base_currency_change_review_expenses,public.base_currency_change_review_participants to service_role;

revoke all on function public.create_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],text) from public,anon,service_role;
revoke all on function public.save_expense_currency_draft(uuid,uuid,uuid,text,bigint,text,uuid,date,text,text,uuid[],text) from public,anon,service_role;
revoke all on function public.finalize_expense_currency_draft(uuid,bigint,numeric,text,text,timestamptz,date,timestamptz,bigint[]) from public,anon,service_role;
revoke all on function public.trip_currency_summary(uuid) from public,anon,service_role;
revoke all on function public.update_expense_v2_amounts(uuid,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid[],bigint[]) from public,anon,service_role;
revoke all on function public.preview_trip_base_currency_change(uuid,text,jsonb) from public,anon,service_role;
revoke all on function public.apply_trip_base_currency_change(uuid) from public,anon,service_role;
grant execute on function public.create_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],text),
 public.save_expense_currency_draft(uuid,uuid,uuid,text,bigint,text,uuid,date,text,text,uuid[],text),
 public.finalize_expense_currency_draft(uuid,bigint,numeric,text,text,timestamptz,date,timestamptz,bigint[]),
 public.trip_currency_summary(uuid),
 public.update_expense_v2_amounts(uuid,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid[],bigint[]),
 public.preview_trip_base_currency_change(uuid,text,jsonb),public.apply_trip_base_currency_change(uuid) to authenticated;

revoke all on function private.guard_currency_compatibility(),private.guard_currency_participant(),private.guard_trip_base_currency() from public,anon,authenticated;
revoke all on private.currency_expense_idempotency,private.currency_draft_finalizations from public,anon,authenticated;
grant all on private.currency_expense_idempotency,private.currency_draft_finalizations to service_role;

commit;
