-- One transaction: no interval in which old clients can overwrite a receipt.
begin;

create role receipt_writer_20261221 nologin noinherit nobypassrls;
create role expense_editor_20261221 nologin noinherit nobypassrls;
create role settlement_command_20261221 nologin noinherit nobypassrls;
grant receipt_writer_20261221, expense_editor_20261221, settlement_command_20261221 to postgres;
grant usage on schema public,private to receipt_writer_20261221,expense_editor_20261221,settlement_command_20261221;
grant execute on function private.settlement_actor(),public.trip_role(uuid),public.is_trip_member(uuid)
  to receipt_writer_20261221,expense_editor_20261221,settlement_command_20261221;

create table private.settlement_commands (
  actor_id uuid references public.profiles on delete cascade,
  operation text, request_id uuid, trip_id uuid not null references public.trips on delete cascade,
  fingerprint bytea not null, result jsonb not null,
  primary key(actor_id,operation,request_id)
);
create table private.direct_receipt_events (
  event_id bigint generated always as identity primary key,
  expense_id uuid not null references public.expenses on delete cascade,
  actor_id uuid references public.profiles on delete set null,
  user_id uuid references public.profiles on delete set null,
  received boolean not null, occurred_at timestamptz not null, request_id uuid not null,
  revision bigint not null
);
create table private.expense_reviews (
  expense_id uuid references public.expenses on delete cascade,
  revision bigint, decision text not null check(decision in ('ledger','keep_closed','reopen')),
  actor_id uuid references public.profiles on delete set null,
  reviewed_at timestamptz not null default clock_timestamp(),
  primary key(expense_id,revision)
);
-- Current ownership only. M/06 inserts on allocation and deletes on final
-- reversal. The history itself is never inferred from the compatibility flag.
create table private.settlement_expense_locks (
  expense_id uuid primary key references public.expenses on delete cascade,
  batch_id uuid,
  legacy_closed boolean not null,
  check (legacy_closed = (batch_id is null))
);
revoke all on private.settlement_commands,private.direct_receipt_events,private.expense_reviews,
  private.settlement_expense_locks from public,anon,authenticated,service_role;
grant select,insert on private.settlement_commands to settlement_command_20261221;
grant insert on private.direct_receipt_events to receipt_writer_20261221;
grant insert on private.expense_reviews to receipt_writer_20261221,expense_editor_20261221;
grant select on private.settlement_expense_locks to receipt_writer_20261221,expense_editor_20261221,settlement_reader_20261221;
grant insert,delete on private.settlement_expense_locks to receipt_writer_20261221;

-- FOR UPDATE needs one UPDATE grant. The lock owner cannot actually change rows.
grant select(id),update(id) on public.trips to settlement_command_20261221;
grant select(trip_id,user_id,status,role),update(id) on public.trip_members to settlement_command_20261221;
grant select(id,trip_id,visibility,created_by),update(id) on public.expenses to settlement_command_20261221;
grant select(id,expense_id),update(id) on public.expense_participants to settlement_command_20261221;
create policy command_trip on public.trips for select to settlement_command_20261221 using(public.is_trip_member(id));
create policy command_trip_lock on public.trips for update to settlement_command_20261221
  using(public.is_trip_member(id)) with check(false);
create policy command_member_lock on public.trip_members for update to settlement_command_20261221
  using(public.is_trip_member(trip_id)) with check(false);
create policy command_trip_readonly on public.trips as restrictive for update to settlement_command_20261221
  using(true) with check(false);
create policy command_member_readonly on public.trip_members as restrictive for update to settlement_command_20261221
  using(true) with check(false);
create policy command_expenses on public.expenses for select to settlement_command_20261221,
  expense_editor_20261221,receipt_writer_20261221
  using(public.is_trip_member(trip_id) and (visibility='trip' or created_by=private.settlement_actor()));
create policy command_shares on public.expense_participants for select to settlement_command_20261221,
  expense_editor_20261221,receipt_writer_20261221 using(expense_id in (select id from public.expenses));
create policy command_expense_lock on public.expenses for update to settlement_command_20261221
  using(public.is_trip_member(trip_id) and (visibility='trip' or created_by=private.settlement_actor())) with check(false);
create policy command_share_lock on public.expense_participants for update to settlement_command_20261221
  using(expense_id in (select id from public.expenses)) with check(false);

create function private.lock_settlement(p_trip_id uuid,p_expense_ids uuid[] default '{}')
returns text language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=private.settlement_actor(); member_role text;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  perform from public.trips where id=p_trip_id for update;
  if not found then raise exception 'trip_not_found'; end if;
  perform from public.trip_members where trip_id=p_trip_id order by user_id for share;
  select role::text into member_role from public.trip_members
    where trip_id=p_trip_id and user_id=actor and status='accepted';
  if not found then raise exception 'trip_not_found'; end if;
  perform from public.expenses where trip_id=p_trip_id and (p_expense_ids is null or id=any(p_expense_ids))
    order by id for update;
  perform from public.expense_participants p join public.expenses e on e.id=p.expense_id
    where e.trip_id=p_trip_id and (p_expense_ids is null or e.id=any(p_expense_ids))
    order by p.id for update of p;
  return member_role;
end $$;

-- Invoke only after reauthorizing under lock. The fingerprint avoids retaining
-- notes or private purchase details. No caller-supplied actor or session flag.
create function private.settlement_command(p_trip_id uuid,p_operation text,p_request_id uuid,
  p_payload jsonb,p_result jsonb default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=private.settlement_actor(); prior private.settlement_commands;
  digest bytea:=sha256(convert_to(p_payload::text,'UTF8'));
begin
  if actor is null or not public.is_trip_member(p_trip_id) or p_request_id is null
    or p_operation is null or p_payload is null then raise exception 'invalid_command'; end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text||':'||p_operation||':'||p_request_id::text,0));
  select * into prior from private.settlement_commands where actor_id=actor
    and operation=p_operation and request_id=p_request_id;
  if found then
    if prior.trip_id<>p_trip_id or prior.fingerprint<>digest then raise exception 'idempotency_conflict'; end if;
    return prior.result;
  end if;
  if p_result is not null then
    insert into private.settlement_commands values(actor,p_operation,p_request_id,p_trip_id,digest,p_result);
    if not found then raise exception 'command_not_saved'; end if;
  end if;
  return p_result;
end $$;
grant create on schema private to settlement_command_20261221,receipt_writer_20261221,expense_editor_20261221;
alter function private.lock_settlement(uuid,uuid[]) owner to settlement_command_20261221;
alter function private.settlement_command(uuid,text,uuid,jsonb,jsonb) owner to settlement_command_20261221;
revoke all on function private.lock_settlement(uuid,uuid[]),private.settlement_command(uuid,text,uuid,jsonb,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function private.lock_settlement(uuid,uuid[]),private.settlement_command(uuid,text,uuid,jsonb,jsonb),
  private.settlement_scope(uuid,uuid[]),private.settlement_version(uuid),private.try_json_object(text)
  to receipt_writer_20261221,expense_editor_20261221;
grant select on public.expenses,public.expense_participants,public.expense_currency_ledger,
  public.expense_participant_minor,private.settlement_revisions,private.settlement_viewer_revisions
  to receipt_writer_20261221,expense_editor_20261221;
grant select(trip_id,user_id,status) on public.trip_members to receipt_writer_20261221,expense_editor_20261221;
grant select(id,base_currency) on public.trips to receipt_writer_20261221,expense_editor_20261221;
grant select(code,active,exponent) on public.currency_catalog to receipt_writer_20261221,expense_editor_20261221;
create policy command_trip_read on public.trips for select to receipt_writer_20261221,expense_editor_20261221
  using(public.is_trip_member(id));
create policy command_currency on public.currency_catalog for select to receipt_writer_20261221,expense_editor_20261221
  using(private.settlement_actor() is not null);
create policy command_ledger on public.expense_currency_ledger for select to receipt_writer_20261221,expense_editor_20261221
  using(expense_id in (select id from public.expenses));
create policy command_minor on public.expense_participant_minor for select to receipt_writer_20261221,expense_editor_20261221
  using(expense_participant_id in (select id from public.expense_participants));

grant update(memo,settlement_status) on public.expenses to receipt_writer_20261221;
grant update(is_settled,settled_at) on public.expense_participants to receipt_writer_20261221;
create policy receipt_payer on public.expenses for update to receipt_writer_20261221
  using(visibility='trip' and paid_by=private.settlement_actor() and public.is_trip_member(trip_id));
create policy receipt_payer_share on public.expense_participants for update to receipt_writer_20261221
  using(expense_id in (select id from public.expenses where visibility='trip' and paid_by=private.settlement_actor()));

-- An ordinary departure is not account erasure. Check the OLD parent while
-- its shares still exist: by the time ON DELETE CASCADE fires it is too late.
create function private.unresolved_departure(e public.expenses)
returns boolean language plpgsql stable security invoker set search_path=pg_catalog as $$
begin
  if e.visibility<>'trip' or e.usage_type<>'shared' then return false; end if;
  -- Avoid computing a whole scope on the normal create path. An absent
  -- minor is not a verified zero: protect a positive legacy amount too.
  if not exists(
    select from public.expense_participants p
      left join public.expense_participant_minor a on a.expense_participant_id=p.id
    where p.expense_id=e.id and p.user_id<>e.paid_by
      and coalesce(a.amount_minor>0,p.amount>0) and not p.is_settled and
      (select count(*) from public.trip_members m where m.trip_id=e.trip_id and m.status='accepted'
        and m.user_id in (p.user_id,e.paid_by))<>2)
  then return false; end if;
  -- Use M/01's exact payment/memo precedence, including common funds,
  -- deposits and public personal expenses. Never infer debt from usage alone.
  return exists(select from private.settlement_scope(e.trip_id,array[e.id]) s where s.shared);
end $$;
-- Check OLD facts on every mutation, including nested legacy RPC writes.
-- User commands always have an actor. The existing service-only erasure
-- path has none; do not turn ordinary membership loss into an erasure veto.
create function private.expense_frozen(e public.expenses)
returns boolean language sql stable security invoker set search_path=pg_catalog as $$
  select e.settlement_status not in ('unsplit','unsettled')
    or exists(select from private.settlement_expense_locks where expense_id=e.id)
    or (e.usage_type='shared' and exists(select from public.expense_participants
      where expense_id=e.id and user_id<>e.paid_by and (is_settled or settled_at is not null)))
    or (private.settlement_actor() is not null and private.unresolved_departure(e))
$$;
-- The only pre-existing payer reassignment is V's service-only FK cleanup.
-- Compare the executing role here, before crossing any definer boundary.
create function private.guard_expense_identity()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
  if new.paid_by<>old.paid_by and (new.paid_by<>old.created_by or current_user<>(
    select pg_get_userbyid(proowner) from pg_proc
      where oid='public.reconcile_account_erasure_expenses(uuid)'::regprocedure))
  then raise exception 'receipt_rpc_required'; end if;
  if old.visibility='private' and current_user<>'expense_editor_20261221'
    and (new.total_amount,new.currency,new.fx_rate,new.amount_base) is distinct from
        (old.total_amount,old.currency,old.fx_rate,old.amount_base)
  then raise exception 'private_expense_rpc_required'; end if;
  return new;
end $$;
create trigger receipt_identity_guard before update of paid_by,total_amount,currency,fx_rate,amount_base on public.expenses
  for each row execute function private.guard_expense_identity();
revoke all on function private.guard_expense_identity(),private.unresolved_departure(public.expenses)
  from public,anon,authenticated,service_role;
create function private.guard_receipt_parent()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare before_memo jsonb; after_memo jsonb; flags jsonb;
begin
  if tg_op='DELETE' then
    if exists(select from public.trips where id=old.trip_id) and private.expense_frozen(old) then
      raise exception 'expense_locked';
    end if;
    return old;
  end if;
  after_memo:=private.try_json_object(new.memo);
  flags:=after_memo->'settledSplits';
  if tg_op='INSERT' then
    if new.settlement_status not in ('unsplit','unsettled') or
      (flags is not null and (jsonb_typeof(flags)<>'object' or exists(
        select from jsonb_each(flags) where value<>'false'::jsonb and
          (key<>new.paid_by::text or value<>'true'::jsonb)))) then
      raise exception 'receipt_rpc_required';
    end if;
    return new;
  end if;
  before_memo:=private.try_json_object(old.memo);
  if new.id<>old.id
    or new.settlement_status<>old.settlement_status
    or coalesce(flags,'{}') is distinct from coalesce(before_memo->'settledSplits','{}')
    or (old.usage_type<>'shared' and new.usage_type='shared')
  then raise exception 'receipt_rpc_required'; end if;
  if private.expense_frozen(old) and
    (new.paid_by,new.total_amount,new.currency,new.fx_rate,new.amount_base,new.usage_type,new.split_type,new.visibility,new.memo,
      new.title,new.expense_date)
    is distinct from
    (old.paid_by,old.total_amount,old.currency,old.fx_rate,old.amount_base,old.usage_type,old.split_type,old.visibility,old.memo,
      old.title,old.expense_date)
  then raise exception 'expense_locked'; end if;
  return new;
end $$;
create trigger receipt_parent_guard before insert or update or delete on public.expenses
  for each row when (current_user<>'receipt_writer_20261221') execute function private.guard_receipt_parent();

create function private.guard_receipt_share()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare e public.expenses;
begin
  select * into e from public.expenses where id=coalesce(old.expense_id,new.expense_id) for key share;
  if not found and tg_op='DELETE' then return old; end if;
  if private.expense_frozen(e) then
    raise exception 'expense_locked';
  end if;
  if tg_op='INSERT' then
    -- The legacy individual creator marker and the payer's own share
    -- never describe money received from an external debtor.
    if new.settled_at is not null or (new.is_settled and new.user_id<>e.paid_by
      and not (e.usage_type='individual' and new.user_id=e.created_by)) then
      raise exception 'receipt_rpc_required';
    end if;
  elsif tg_op='UPDATE' and
    ((new.id,new.is_settled,new.settled_at) is distinct from (old.id,old.is_settled,old.settled_at)
     or (old.is_settled and new.user_id<>old.user_id)) then
    raise exception 'receipt_rpc_required';
  end if;
  return case when tg_op='DELETE' then old else new end;
end $$;
create trigger receipt_share_guard before insert or update or delete on public.expense_participants
  for each row when (current_user<>'receipt_writer_20261221') execute function private.guard_receipt_share();

create function private.guard_settlement_currency()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
  if tg_table_name='trips' then
    if exists(select from public.expenses e where e.trip_id=old.id and private.expense_frozen(e)) then
      raise exception 'expense_locked';
    end if;
  elsif (new.original_currency,new.original_amount_minor,new.base_currency,new.base_amount_minor,new.fx_to_base)
      is not distinct from
      (old.original_currency,old.original_amount_minor,old.base_currency,old.base_amount_minor,old.fx_to_base) then
    -- V's legacy writer replaces the entire FX snapshot even for split-only edits.
    return old;
  end if;
  return new;
end $$;
create trigger settlement_base_guard before update of base_currency on public.trips
  for each row when (old.base_currency is distinct from new.base_currency)
  execute function private.guard_settlement_currency();
create trigger settlement_split_fx before update on public.expense_currency_ledger
  for each row when (current_user='expense_currency_writer_20260911')
  execute function private.guard_settlement_currency();
revoke all on function private.expense_frozen(public.expenses),private.guard_receipt_parent(),
  private.guard_receipt_share(),private.guard_settlement_currency() from public,anon,authenticated,service_role;
grant execute on function private.expense_frozen(public.expenses),private.unresolved_departure(public.expenses)
  to expense_editor_20261221;

create function private.expense_result(p_trip_id uuid,p_expense_id uuid,p_changed boolean)
returns jsonb language sql stable security invoker set search_path=pg_catalog as $$
  select jsonb_build_object('trip_id',p_trip_id,'expense_id',p_expense_id,
    'affected_ids',jsonb_build_array(p_expense_id),'changed',p_changed,
    'revision',revision::text,'viewer_revision',viewer_revision::text)
  from private.settlement_version(p_trip_id)
$$;
create function private.receipt_memo(p_memo text,p_flags jsonb)
returns text language sql security invoker set search_path=pg_catalog as $$
  select jsonb_set(coalesce(private.try_json_object(p_memo),jsonb_build_object('memo',p_memo)),
    '{settledSplits}',p_flags)::text
$$;
revoke all on function private.expense_result(uuid,uuid,boolean),private.receipt_memo(text,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function private.expense_result(uuid,uuid,boolean) to receipt_writer_20261221,expense_editor_20261221;
grant execute on function private.receipt_memo(text,jsonb),public.trip_settlement_snapshot(uuid) to receipt_writer_20261221;

create function public.set_direct_receipt(p_expense_id uuid,p_user_id uuid,p_received boolean,
  p_expected_revision bigint,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  actor uuid:=private.settlement_actor(); tid uuid; target record; stamp timestamptz;
  payload jsonb:=jsonb_build_array(p_expense_id,p_user_id,p_received,p_expected_revision);
  result jsonb; snapshot jsonb; flags jsonb; parent_status text;
begin
  select trip_id into tid from public.expenses where id=p_expense_id and paid_by=actor and visibility='trip';
  if not found or p_user_id is null or p_user_id=actor or p_received is null then
    raise exception 'receipt_denied';
  end if;
  perform private.lock_settlement(tid,array[p_expense_id]);
  select * into target from private.settlement_scope(tid,array[p_expense_id]) s
    where (s.participant).user_id=p_user_id and s.amount_minor>0
      and (s.expense).paid_by=actor and s.shared
      and exists(select from public.trip_members where trip_id=tid and user_id=p_user_id and status='accepted');
  if not found then raise exception 'receipt_denied'; end if;
  result:=private.settlement_command(tid,'set_direct_receipt',p_request_id,payload);
  if result is not null then return result; end if;
  snapshot:=public.trip_settlement_snapshot(tid);
  if (snapshot->>'revision')::bigint is distinct from p_expected_revision then raise exception 'stale'; end if;
  if target.can_confirm_direct_receipt is not true or target.settlement_kind not in ('open','direct')
    or snapshot->'complete' is distinct from 'true'::jsonb or snapshot->'active_batch' is distinct from 'null'::jsonb
    or exists(select from private.settlement_expense_locks where expense_id=p_expense_id)
  then raise exception 'expense_locked'; end if;
  if (target.participant).is_settled=p_received then
    result:=private.expense_result(tid,p_expense_id,false);
  else
    stamp:=clock_timestamp();
    update public.expense_participants set is_settled=p_received,settled_at=case when p_received then stamp end
      where id=(target.participant).id and user_id=p_user_id and expense_id=p_expense_id and is_settled<>p_received;
    if not found then raise exception 'receipt_target_missing'; end if;
    select case when bool_and(p.is_settled) then 'settled' else 'unsplit' end into parent_status
      from public.expense_participants p join public.expense_participant_minor m on m.expense_participant_id=p.id
      where p.expense_id=p_expense_id and p.user_id<>actor and m.amount_minor>0;
    flags:=coalesce(private.try_json_object((target.expense).memo)->'settledSplits','{}');
    if jsonb_typeof(flags)<>'object' then raise exception 'invalid_receipt_memo'; end if;
    update public.expenses set settlement_status=parent_status,
      memo=private.receipt_memo(memo,flags||jsonb_build_object(p_user_id::text,p_received))
      where id=p_expense_id and paid_by=actor and trip_id=tid;
    if not found then raise exception 'receipt_parent_missing'; end if;
    result:=private.expense_result(tid,p_expense_id,true);
    insert into private.direct_receipt_events(expense_id,actor_id,user_id,received,occurred_at,request_id,revision)
      values(p_expense_id,actor,p_user_id,p_received,stamp,p_request_id,(result->>'revision')::bigint);
    if not found then raise exception 'receipt_event_missing'; end if;
  end if;
  return private.settlement_command(tid,'set_direct_receipt',p_request_id,payload,result);
end $$;
grant create on schema public to receipt_writer_20261221,expense_editor_20261221;
alter function public.set_direct_receipt(uuid,uuid,boolean,bigint,uuid) owner to receipt_writer_20261221;
revoke all on function public.set_direct_receipt(uuid,uuid,boolean,bigint,uuid) from public,anon,authenticated,service_role;
grant execute on function public.set_direct_receipt(uuid,uuid,boolean,bigint,uuid) to authenticated;

-- Preserve M/01's row contract. A reviewed historical closure is a non-direct
-- closure on the old wire; legacy_closed distinguishes it from a batch.
alter function private.settlement_scope(uuid,uuid[]) rename to settlement_scope_unreviewed;
create function private.settlement_scope(p_trip_id uuid,p_ids uuid[] default null)
returns table(expense public.expenses,ledger public.expense_currency_ledger,
  participant public.expense_participants,amount_minor bigint,first_share boolean,
  shared boolean,outstanding boolean,reasons text[],settlement_kind text,can_confirm_direct_receipt boolean)
language sql stable security invoker set search_path=pg_catalog as $$
  select s.expense,s.ledger,s.participant,s.amount_minor,s.first_share,s.shared,
    s.outstanding and not coalesce(l.legacy_closed,false),
    case when l.legacy_closed then array_remove(array_remove(s.reasons,'ambiguous_status'),'departed')
      else s.reasons end,
    case when l.legacy_closed then 'batch' else s.settlement_kind end,
    s.can_confirm_direct_receipt and l.expense_id is null
  from private.settlement_scope_unreviewed(p_trip_id,p_ids) s
    left join private.settlement_expense_locks l on l.expense_id=(s.expense).id
$$;
alter function private.settlement_rows(uuid,uuid[]) rename to settlement_rows_base;
create function private.settlement_rows(p_trip_id uuid,p_ids uuid[])
returns table(expense_date date,id uuid,payload jsonb)
language sql stable security invoker set search_path=pg_catalog as $$
  select r.expense_date,r.id,r.payload||jsonb_build_object('legacy_closed',coalesce(l.legacy_closed,false))
  from private.settlement_rows_base(p_trip_id,p_ids) r
    left join private.settlement_expense_locks l on l.expense_id=r.id
$$;
revoke all on function private.settlement_scope(uuid,uuid[]),private.settlement_rows(uuid,uuid[])
  from public,anon,authenticated,service_role;
grant execute on function private.settlement_scope(uuid,uuid[]) to settlement_reader_20261221,
  receipt_writer_20261221,expense_editor_20261221;
grant execute on function private.settlement_rows(uuid,uuid[]) to settlement_reader_20261221;

-- Keep S's visibility/deposit guards. Its trusted visibility identity is the
-- function owner; replace the old bypass owner with the RLS editor.
grant expense_visibility_writer_20260714 to postgres;
alter function private.apply_expense_visibility(uuid,text) owner to expense_editor_20261221;
revoke expense_visibility_writer_20260714 from postgres;
revoke all on function private.apply_expense_visibility(uuid,text) from public,anon,authenticated,service_role;
grant execute on function private.apply_expense_visibility(uuid,text) to postgres;
grant insert(trip_id,schedule_id,title,total_amount,currency,fx_rate,amount_base,paid_by,expense_date,
    memo,usage_type,visibility,created_by),
  update(title,total_amount,currency,fx_rate,amount_base,expense_date,memo,usage_type,visibility),
  delete on public.expenses to expense_editor_20261221;
grant insert(expense_id,user_id,amount),delete on public.expense_participants to expense_editor_20261221;
grant insert,update on public.expense_currency_ledger to expense_editor_20261221;
grant insert on public.expense_participant_minor to expense_editor_20261221;
create policy editor_private_create on public.expenses for insert to expense_editor_20261221
  with check(visibility='private' and created_by=private.settlement_actor() and paid_by=created_by
    and public.trip_role(trip_id) in ('owner','editor'));
create policy editor_change on public.expenses for update to expense_editor_20261221
  using(public.trip_role(trip_id) in ('owner','editor') and
    (created_by=private.settlement_actor() or visibility='trip'));
create policy editor_remove on public.expenses for delete to expense_editor_20261221
  using(created_by=private.settlement_actor() and public.trip_role(trip_id) in ('owner','editor'));
create policy editor_split_insert on public.expense_participants for insert to expense_editor_20261221
  with check(expense_id in (select id from public.expenses where visibility='trip'
    and public.trip_role(trip_id) in ('owner','editor')));
create policy editor_split_delete on public.expense_participants for delete to expense_editor_20261221
  using(expense_id in (select id from public.expenses where visibility='trip'
    and public.trip_role(trip_id) in ('owner','editor')));
create policy editor_minor on public.expense_participant_minor for insert to expense_editor_20261221
  with check(expense_participant_id in (select p.id from public.expense_participants p
    join public.expenses e on e.id=p.expense_id where e.visibility='trip'
    and public.trip_role(e.trip_id) in ('owner','editor')));
create policy editor_attach on public.expense_currency_ledger for insert to expense_editor_20261221
  with check(expense_id in (select id from public.expenses where visibility='trip'
    and created_by=private.settlement_actor() and public.trip_role(trip_id) in ('owner','editor')));
create policy editor_amount on public.expense_currency_ledger for update to expense_editor_20261221
  using(expense_id in (select id from public.expenses where visibility='trip'
    and public.trip_role(trip_id) in ('owner','editor')));
-- Only the exact-minor writer additionally qualifies. Other roles retain V's
-- original compatibility rounding and prohibition on direct ledger changes.
drop trigger expense_currency_compatibility_guard on public.expenses;
create trigger expense_currency_compatibility_guard before insert or update of total_amount,currency,fx_rate,amount_base
  on public.expenses for each row when (current_user<>'expense_editor_20261221')
  execute function private.guard_currency_compatibility();
drop trigger expense_currency_participant_guard on public.expense_participants;
create trigger expense_currency_participant_guard before insert or update or delete on public.expense_participants
  for each row when (current_user<>'expense_editor_20261221') execute function private.guard_currency_participant();

grant execute on function private.validate_currency_provenance(text,text,numeric,text,text,timestamptz,date,timestamptz,uuid)
  to expense_editor_20261221;
create function private.expense_quote(p_trip_id uuid,p_data jsonb)
returns public.expense_currency_ledger language plpgsql security invoker set search_path=pg_catalog as $$
declare q public.expense_currency_ledger; oe smallint; be smallint;
begin
  if jsonb_typeof(p_data)<>'object' or not p_data ?& array['original_currency','original_amount_minor',
      'base_amount_minor','fx_to_base','fx_kind','shares']
    or p_data-array['original_currency','original_amount_minor','base_amount_minor','fx_to_base',
      'fx_kind','provider','quoted_at','rate_date','fetched_at','shares']<>'{}'::jsonb
    or exists(select from jsonb_each(p_data) where key<>'shares' and jsonb_typeof(value)<>'string')
    or p_data->>'original_amount_minor' !~ '^(0|[1-9][0-9]*)$'
    or p_data->>'base_amount_minor' !~ '^(0|[1-9][0-9]*)$'
    or p_data->>'fx_to_base' !~ '^[0-9]{1,18}([.][0-9]{1,12})?$'
  then raise exception 'invalid_quote'; end if;
  q:=jsonb_populate_record(null::public.expense_currency_ledger,p_data);
  select exponent into oe from public.currency_catalog where active and code=q.original_currency;
  select base_currency,exponent into q.base_currency,be from private.settlement_version(p_trip_id);
  if oe is null or be is null or q.base_amount_minor<>round(q.original_amount_minor::numeric*q.fx_to_base*
    power(10::numeric,be-oe)) then raise exception 'expense_base_amount_mismatch'; end if;
  perform private.validate_currency_provenance(q.original_currency,q.base_currency,q.fx_to_base,q.fx_kind,
    q.provider,q.quoted_at,q.rate_date,q.fetched_at,private.settlement_actor());
  if not isfinite(coalesce(q.quoted_at,now())) or not isfinite(coalesce(q.fetched_at,now()))
    or not isfinite(coalesce(q.rate_date,current_date)) then raise exception 'invalid_quote'; end if;
  if q.fx_kind='manual_actual' then q.confirmed_by:=private.settlement_actor(); end if;
  q.confirmed_at:=clock_timestamp();
  return q;
end $$;

create function private.check_expense_shares(e public.expenses,p_shares jsonb,p_total bigint)
returns void language plpgsql security invoker set search_path=pg_catalog as $$
begin
  if jsonb_typeof(p_shares) is distinct from 'object' or p_shares='{}'::jsonb or exists(
    select from jsonb_each(p_shares) where key<>key::uuid::text or jsonb_typeof(value)<>'string'
      or value#>>'{}' !~ '^(0|[1-9][0-9]*)$')
    or (select sum(value::bigint) from jsonb_each_text(p_shares)) is distinct from p_total::numeric
  then raise exception 'expense_participants_invalid'; end if;
  if exists(
    (select key::uuid from jsonb_object_keys(p_shares) key union select e.paid_by
     union select user_id from public.expense_participants where expense_id=e.id)
    except select user_id from public.trip_members where trip_id=e.trip_id and status='accepted'
  ) then raise exception 'expense_participant_not_accepted_member'; end if;
end $$;

create function private.attach_expense_ledger(e public.expenses,p_data jsonb)
returns void language plpgsql security invoker set search_path=pg_catalog as $$
declare q public.expense_currency_ledger:=private.expense_quote(e.trip_id,p_data);
  oe smallint; be smallint; shares jsonb:=p_data->'shares'; n int;
begin
  perform private.check_expense_shares(e,shares,q.base_amount_minor);
  select exponent into oe from public.currency_catalog where code=q.original_currency;
  select exponent into be from public.currency_catalog where code=q.base_currency;
  if e.currency<>q.original_currency or e.total_amount*power(10::numeric,oe)<>q.original_amount_minor
    or e.amount_base*power(10::numeric,be) is distinct from q.base_amount_minor::numeric
    or exists(select from public.expense_currency_ledger where expense_id=e.id and fx_kind<>'legacy_unknown')
    or (select jsonb_object_agg(user_id::text,(amount*power(10::numeric,be))::bigint::text)
        from public.expense_participants where expense_id=e.id) is distinct from shares
    or exists(select from public.expense_participants where expense_id=e.id and
      amount*power(10::numeric,be)<>(shares->>user_id::text)::bigint)
  then raise exception 'legacy_mismatch'; end if;
  q.expense_id:=e.id;
  update public.expenses set fx_rate=q.fx_to_base where id=e.id and created_by=private.settlement_actor();
  if not found then raise exception 'expense_not_found'; end if;
  insert into public.expense_currency_ledger select (q).*
    on conflict(expense_id) do update set
      (original_currency,original_amount_minor,base_currency,base_amount_minor,fx_to_base,fx_kind,
       provider,quoted_at,rate_date,fetched_at,confirmed_by,confirmed_at)=
      (q.original_currency,q.original_amount_minor,q.base_currency,q.base_amount_minor,q.fx_to_base,q.fx_kind,
       q.provider,q.quoted_at,q.rate_date,q.fetched_at,q.confirmed_by,q.confirmed_at)
    where public.expense_currency_ledger.fx_kind='legacy_unknown';
  if not found then raise exception 'legacy_mismatch'; end if;
  insert into public.expense_participant_minor
    select id,(shares->>user_id::text)::bigint from public.expense_participants where expense_id=e.id
    on conflict do nothing;
  select count(*) into n from public.expense_participants p join public.expense_participant_minor m
    on m.expense_participant_id=p.id where p.expense_id=e.id and m.amount_minor=(shares->>p.user_id::text)::bigint;
  if n<>(select count(*) from jsonb_object_keys(shares)) then raise exception 'legacy_mismatch'; end if;
end $$;

create function private.review_closure(e public.expenses,p_decision text)
returns void language plpgsql security definer set search_path=pg_catalog as $$
declare kept boolean; flags jsonb;
begin
  if private.settlement_actor() is distinct from e.paid_by or e.visibility<>'trip'
    or not public.is_trip_member(e.trip_id) then raise exception 'review_denied'; end if;
  select legacy_closed into kept from private.settlement_expense_locks where expense_id=e.id;
  if kept is false or (kept and p_decision<>'reopen') or not exists(
    select from private.settlement_scope_unreviewed(e.trip_id,array[e.id]) s
    where s.shared and (s.expense).paid_by=private.settlement_actor()
      and (s.reasons=array['ambiguous_status'] or (kept and cardinality(s.reasons)=0))
      and s.amount_minor>0 and (s.participant).user_id<>e.paid_by
  ) or exists(select from public.expense_participants p where p.expense_id=e.id and not exists(
      select from public.trip_members m where m.trip_id=e.trip_id and m.user_id=p.user_id and m.status='accepted'))
  then raise exception 'review_unavailable'; end if;
  if p_decision='keep_closed' then
    insert into private.settlement_expense_locks values(e.id,null,true);
    if not found then raise exception 'review_unavailable'; end if;
    update public.expenses set settlement_status='settled' where id=e.id;
  else
    if kept then
      delete from private.settlement_expense_locks where expense_id=e.id and legacy_closed;
      if not found then raise exception 'review_unavailable'; end if;
    end if;
    update public.expense_participants set is_settled=false,settled_at=null
      where expense_id=e.id and user_id<>e.paid_by and (is_settled or settled_at is not null);
    select jsonb_object_agg(user_id::text,is_settled) into flags from public.expense_participants where expense_id=e.id;
    update public.expenses set settlement_status='unsplit',memo=private.receipt_memo(memo,flags) where id=e.id;
  end if;
  if not found then raise exception 'expense_not_found'; end if;
end $$;
alter function private.review_closure(public.expenses,text) owner to receipt_writer_20261221;
revoke all on function private.review_closure(public.expenses,text),private.attach_expense_ledger(public.expenses,jsonb),
  private.check_expense_shares(public.expenses,jsonb,bigint),private.expense_quote(uuid,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function private.review_closure(public.expenses,text),private.attach_expense_ledger(public.expenses,jsonb),
  private.check_expense_shares(public.expenses,jsonb,bigint),private.expense_quote(uuid,jsonb) to expense_editor_20261221;

create function public.review_expense(p_trip_id uuid,p_expense_id uuid,p_decision text,
  p_expected_revision bigint,p_request_id uuid,p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare e public.expenses; member_role text; result jsonb;
  payload jsonb:=jsonb_build_array(p_expense_id,p_decision,p_expected_revision,p_data);
begin
  member_role:=private.lock_settlement(p_trip_id,array[p_expense_id]);
  select * into e from public.expenses where id=p_expense_id and trip_id=p_trip_id and visibility='trip';
  if not found or p_data is null or p_decision is null or p_decision not in ('ledger','keep_closed','reopen')
    or (p_decision='ledger' and (member_role not in ('owner','editor') or e.created_by<>private.settlement_actor()))
    or (p_decision<>'ledger' and (e.paid_by<>private.settlement_actor() or p_data<>'{}'))
  then raise exception 'review_denied'; end if;
  result:=private.settlement_command(p_trip_id,'review_expense',p_request_id,payload);
  if result is not null then return result; end if;
  if (select revision from private.settlement_version(p_trip_id)) is distinct from p_expected_revision then
    raise exception 'stale';
  end if;
  if p_decision='ledger' then
    if exists(select from private.settlement_expense_locks where expense_id=e.id) then raise exception 'expense_locked'; end if;
    perform private.attach_expense_ledger(e,p_data);
  else
    perform private.review_closure(e,p_decision);
  end if;
  result:=private.expense_result(p_trip_id,e.id,true);
  insert into private.expense_reviews(expense_id,revision,decision,actor_id)
    values(e.id,(result->>'revision')::bigint,p_decision,private.settlement_actor());
  if not found then raise exception 'review_not_saved'; end if;
  return private.settlement_command(p_trip_id,'review_expense',p_request_id,payload,result);
end $$;
alter function public.review_expense(uuid,uuid,text,bigint,uuid,jsonb) owner to expense_editor_20261221;
revoke all on function public.review_expense(uuid,uuid,text,bigint,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.review_expense(uuid,uuid,text,bigint,uuid,jsonb) to authenticated;

create function private.change_expense_amounts(e public.expenses,p_command text,p_data jsonb)
returns boolean language plpgsql security invoker set search_path=pg_catalog as $$
declare prior public.expense_currency_ledger; q public.expense_currency_ledger;
  shares jsonb:=p_data->'shares'; old_shares jsonb; be smallint; oe smallint; n int; changed boolean:=false;
begin
  select * into prior from public.expense_currency_ledger where expense_id=e.id;
  if not found or prior.fx_kind='legacy_unknown' or e.visibility<>'trip'
    or exists(select from private.settlement_scope(e.trip_id,array[e.id]) where cardinality(reasons)>0)
  then raise exception 'expense_review_required'; end if;
  if p_command='split' then
    if p_data-'shares'<>'{}'::jsonb then raise exception 'invalid_split'; end if;
    q:=prior;
  else
    q:=private.expense_quote(e.trip_id,p_data);
  end if;
  perform private.check_expense_shares(e,shares,q.base_amount_minor);
  select exponent into be from public.currency_catalog where code=q.base_currency and active;
  if be is null then raise exception 'invalid_base_currency'; end if;
  select jsonb_object_agg(p.user_id::text,m.amount_minor::text) into old_shares
    from public.expense_participants p join public.expense_participant_minor m on m.expense_participant_id=p.id
    where p.expense_id=e.id;
  if (q.original_currency,q.original_amount_minor,q.base_currency,q.base_amount_minor,q.fx_to_base,
      q.fx_kind,q.provider,q.quoted_at,q.rate_date,q.fetched_at) is distinct from
     (prior.original_currency,prior.original_amount_minor,prior.base_currency,prior.base_amount_minor,prior.fx_to_base,
      prior.fx_kind,prior.provider,prior.quoted_at,prior.rate_date,prior.fetched_at) then
    select exponent into oe from public.currency_catalog where code=q.original_currency and active;
    update public.expenses set total_amount=q.original_amount_minor::numeric/power(10::numeric,oe),
      amount_base=q.base_amount_minor::numeric/power(10::numeric,be),fx_rate=q.fx_to_base,currency=q.original_currency
      where id=e.id;
    if not found then raise exception 'expense_not_found'; end if;
    update public.expense_currency_ledger set original_currency=q.original_currency,
      original_amount_minor=q.original_amount_minor,base_amount_minor=q.base_amount_minor,
      fx_to_base=q.fx_to_base,fx_kind=q.fx_kind,provider=q.provider,quoted_at=q.quoted_at,
      rate_date=q.rate_date,fetched_at=q.fetched_at,confirmed_by=q.confirmed_by,confirmed_at=q.confirmed_at
      where expense_id=e.id;
    if not found then raise exception 'expense_v2_required'; end if;
    changed:=true;
  end if;
  if old_shares is distinct from shares then
    delete from public.expense_participants where expense_id=e.id;
    get diagnostics n=row_count;
    if n<>(select count(*) from jsonb_object_keys(old_shares)) then raise exception 'split_delete_failed'; end if;
    -- The minor INSERT policy must see the new participants in its own
    -- statement snapshot, not just the RETURNING rows of a sibling CTE.
    insert into public.expense_participants(expense_id,user_id,amount)
      select e.id,key::uuid,value::numeric/power(10::numeric,be) from jsonb_each_text(shares) order by key;
    get diagnostics n=row_count;
    if n<>(select count(*) from jsonb_object_keys(shares)) then raise exception 'split_insert_failed'; end if;
    insert into public.expense_participant_minor(expense_participant_id,amount_minor)
      select id,(shares->>user_id::text)::bigint from public.expense_participants where expense_id=e.id;
    get diagnostics n=row_count;
    if n<>(select count(*) from jsonb_object_keys(shares)) then raise exception 'split_insert_failed'; end if;
    changed:=true;
  end if;
  return changed;
end $$;

create function private.edit_expense(e public.expenses,p_data jsonb)
returns boolean language plpgsql security invoker set search_path=pg_catalog as $$
declare
  title_value text:=coalesce(p_data->>'title',e.title);
  date_value date:=coalesce((p_data->>'expense_date')::date,e.expense_date);
  usage_value text:=coalesce(p_data->>'usage_type',e.usage_type);
  visibility_value text:=coalesce(p_data->>'visibility',e.visibility);
  memo_value text:=e.memo; fields jsonb;
begin
  if p_data-array['title','expense_date','usage_type','visibility','memo']<>'{}'::jsonb
    or exists(select from jsonb_each(p_data) where jsonb_typeof(value)<>case when key='memo' then 'object' else 'string' end)
    or btrim(title_value)='' or not isfinite(date_value) or usage_value not in ('individual','private','shared')
    or visibility_value not in ('trip','private') then raise exception 'invalid_edit'; end if;
  if p_data ? 'memo' then
    fields:=coalesce(private.try_json_object(e.memo),jsonb_build_object('memo',e.memo));
    if fields is distinct from (fields||(p_data->'memo')) then memo_value:=(fields||(p_data->'memo'))::text; end if;
  end if;
  if (title_value,date_value,usage_value,visibility_value,memo_value) is not distinct from
     (e.title,e.expense_date,e.usage_type,e.visibility,e.memo) then return false; end if;
  update public.expenses set title=title_value,expense_date=date_value,usage_type=usage_value,
    visibility=visibility_value,memo=memo_value where id=e.id and created_by=private.settlement_actor();
  if not found then raise exception 'expense_not_found'; end if;
  return true;
end $$;
revoke all on function private.change_expense_amounts(public.expenses,text,jsonb),private.edit_expense(public.expenses,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function private.change_expense_amounts(public.expenses,text,jsonb),private.edit_expense(public.expenses,jsonb)
  to expense_editor_20261221;

create function public.save_expense_change(p_trip_id uuid,p_expense_id uuid,p_command text,
  p_expected_revision bigint,p_request_id uuid,p_data jsonb default '{}',p_expected_viewer_revision bigint default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  e public.expenses; v record; result jsonb; changed boolean; actor uuid:=private.settlement_actor();
  payload jsonb:=jsonb_build_array(p_expense_id,p_command,p_expected_revision,p_data,p_expected_viewer_revision);
begin
  if private.lock_settlement(p_trip_id,array[p_expense_id]) not in ('owner','editor')
    or p_command is null or p_command not in ('amounts','split','edit','delete')
    or jsonb_typeof(p_data) is distinct from 'object' or (p_command='delete' and p_data<>'{}'::jsonb)
  then raise exception 'expense_update_denied'; end if;
  select * into e from public.expenses where id=p_expense_id and trip_id=p_trip_id;
  if not found and p_command='delete' then
    result:=private.settlement_command(p_trip_id,'save_expense_change',p_request_id,payload);
    if result is not null then return result; end if;
  end if;
  if e.id is null or (e.created_by<>actor and (p_command not in ('amounts','split') or e.visibility<>'trip'))
  then raise exception 'expense_update_denied'; end if;
  result:=private.settlement_command(p_trip_id,'save_expense_change',p_request_id,payload);
  if result is not null then return result; end if;
  select * into v from private.settlement_version(p_trip_id);
  if v.revision is distinct from p_expected_revision or
    ((e.visibility='private' or p_data ? 'visibility' or p_expected_viewer_revision is not null)
      and v.viewer_revision is distinct from p_expected_viewer_revision)
  then raise exception 'stale'; end if;
  if private.expense_frozen(e) then raise exception 'expense_locked'; end if;
  case p_command
    when 'delete' then
      delete from public.expenses where id=e.id and created_by=actor;
      if not found then raise exception 'expense_not_found'; end if;
      changed:=true;
    when 'edit' then changed:=private.edit_expense(e,p_data);
    else changed:=private.change_expense_amounts(e,p_command,p_data);
  end case;
  return private.settlement_command(p_trip_id,'save_expense_change',p_request_id,payload,
    private.expense_result(p_trip_id,e.id,changed));
end $$;

create function public.save_private_expense(p_trip_id uuid,p_title text,p_original_amount_minor bigint,
  p_original_currency text,p_fx_to_base numeric,p_expense_date date,p_expected_revision bigint,
  p_expected_viewer_revision bigint,p_request_id uuid,p_expense_id uuid default null,
  p_schedule_id uuid default null,p_memo jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  actor uuid:=private.settlement_actor(); e public.expenses; v record; oe smallint;
  original numeric; base_minor bigint; base numeric; fields jsonb; result jsonb; changed boolean:=true;
  payload jsonb:=jsonb_build_array(p_title,p_original_amount_minor,p_original_currency,trim_scale(p_fx_to_base),
    p_expense_date,p_expected_revision,p_expected_viewer_revision,p_expense_id,p_schedule_id,p_memo);
begin
  if private.lock_settlement(p_trip_id,array[p_expense_id]) not in ('owner','editor') then
    raise exception 'expense_update_denied';
  end if;
  if p_expense_id is not null then
    select * into e from public.expenses where id=p_expense_id and trip_id=p_trip_id
      and visibility='private' and created_by=actor and paid_by=actor;
    if not found or (p_schedule_id is not null and p_schedule_id is distinct from e.schedule_id) then
      raise exception 'expense_update_denied';
    end if;
  end if;
  result:=private.settlement_command(p_trip_id,'save_private_expense',p_request_id,payload);
  if result is not null then return result; end if;
  select * into v from private.settlement_version(p_trip_id);
  if (p_expected_revision,p_expected_viewer_revision) is distinct from (v.revision,v.viewer_revision)
  then raise exception 'stale'; end if;
  select exponent into oe from public.currency_catalog where code=p_original_currency and active;
  if oe is null or v.exponent is null or p_original_amount_minor is null or p_original_amount_minor<0
    or p_fx_to_base is null or p_fx_to_base<=0 or p_fx_to_base>=1e18 or scale(p_fx_to_base)>12
    or (p_original_currency=v.base_currency and p_fx_to_base<>1)
    or nullif(btrim(p_title),'') is null or p_expense_date is null or not isfinite(p_expense_date)
    or jsonb_typeof(p_memo) is distinct from 'object'
  then raise exception 'invalid_private_expense'; end if;
  original:=p_original_amount_minor::numeric/power(10::numeric,oe);
  base_minor:=round(p_original_amount_minor::numeric*p_fx_to_base*power(10::numeric,v.exponent-oe))::bigint;
  base:=base_minor::numeric/power(10::numeric,v.exponent);
  if p_expense_id is null then
    insert into public.expenses(trip_id,schedule_id,title,total_amount,currency,fx_rate,amount_base,
      paid_by,expense_date,memo,usage_type,visibility,created_by)
      values(p_trip_id,p_schedule_id,p_title,original,p_original_currency,p_fx_to_base,base,
        actor,p_expense_date,p_memo::text,'individual','private',actor) returning id into e.id;
    if not found then raise exception 'expense_create_failed'; end if;
  else
    fields:=coalesce(private.try_json_object(e.memo),jsonb_build_object('memo',e.memo));
    changed:=(e.title,e.total_amount,e.currency,e.fx_rate,e.amount_base,e.expense_date,fields)
      is distinct from (p_title,original,p_original_currency,p_fx_to_base,base,p_expense_date,fields||p_memo);
    if changed then
      update public.expenses set title=p_title,total_amount=original,currency=p_original_currency,
        fx_rate=p_fx_to_base,amount_base=base,expense_date=p_expense_date,memo=(fields||p_memo)::text
        where id=e.id and visibility='private' and created_by=actor;
      if not found then raise exception 'expense_not_found'; end if;
    end if;
  end if;
  return private.settlement_command(p_trip_id,'save_private_expense',p_request_id,payload,
    private.expense_result(p_trip_id,e.id,changed));
end $$;
alter function public.save_expense_change(uuid,uuid,text,bigint,uuid,jsonb,bigint) owner to expense_editor_20261221;
alter function public.save_private_expense(uuid,text,bigint,text,numeric,date,bigint,bigint,uuid,uuid,uuid,jsonb)
  owner to expense_editor_20261221;
revoke all on function public.save_expense_change(uuid,uuid,text,bigint,uuid,jsonb,bigint),
  public.save_private_expense(uuid,text,bigint,text,numeric,date,bigint,bigint,uuid,uuid,uuid,jsonb)
  from public,anon,authenticated,service_role;
grant execute on function public.save_expense_change(uuid,uuid,text,bigint,uuid,jsonb,bigint),
  public.save_private_expense(uuid,text,bigint,text,numeric,date,bigint,bigint,uuid,uuid,uuid,jsonb)
  to authenticated;
revoke create on schema public from receipt_writer_20261221,expense_editor_20261221;
revoke create on schema private from settlement_command_20261221,receipt_writer_20261221,expense_editor_20261221;
commit;
