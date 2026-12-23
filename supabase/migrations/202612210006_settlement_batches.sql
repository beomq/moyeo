-- One atomic installation: allocation, receipt and reversal share the same
-- parent locks. No payment processor and no synthetic direct receipts.
begin;

create table private.settlement_batches (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips on delete cascade,
  source_revision bigint not null check (source_revision>=0),
  batch_version bigint not null default 1 check (batch_version>0),
  base_currency text not null references public.currency_catalog(code),
  exponent smallint not null check (exponent between 0 and 4),
  status text not null check (status in ('open','partial','closed','cancelling','cancelled','review')),
  review_reason text,
  opened_by uuid references public.profiles on delete set null,
  opened_at timestamptz not null default clock_timestamp(),
  closed_at timestamptz,
  cancel_requested_by uuid references public.profiles on delete set null,
  cancel_requested_at timestamptz,
  cancelled_at timestamptz,
  check (status<>'review' or review_reason is not null),
  check (status<>'closed' or closed_at is not null),
  check ((status='cancelled')=(cancelled_at is not null)),
  check (status not in ('cancelling','cancelled') or cancel_requested_at is not null),
  unique(id,source_revision)
);
create unique index settlement_one_active on private.settlement_batches(trip_id)
  where status in ('open','partial','cancelling','review');
create index settlement_history on private.settlement_batches(trip_id,opened_at,id);

-- Source IDs are historical evidence, not cascading foreign keys: a cancelled
-- expense may subsequently be deleted/re-split. Personal FKs can be anonymised.
create table private.settlement_batch_shares (
  batch_id uuid,
  source_revision bigint not null,
  expense_id uuid not null,
  participant_id uuid,
  debtor_id uuid references public.profiles on delete set null,
  payer_id uuid references public.profiles on delete set null,
  amount_minor bigint not null check (amount_minor>0),
  original_status text not null check (original_status in ('unsplit','unsettled')),
  released_at timestamptz,
  primary key(batch_id,participant_id),
  foreign key(batch_id,source_revision) references private.settlement_batches(id,source_revision) on delete cascade,
  check (debtor_id<>payer_id)
);
create unique index settlement_one_allocation on private.settlement_batch_shares(participant_id)
  where released_at is null;
create index settlement_expense_history on private.settlement_batch_shares(expense_id,batch_id);

create table private.settlement_transfers (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid not null references private.settlement_batches on delete cascade,
  position integer not null check (position>0),
  from_user_id uuid references public.profiles on delete set null,
  to_user_id uuid references public.profiles on delete set null,
  amount_minor bigint not null check (amount_minor>0),
  received_by uuid references public.profiles on delete set null,
  received_at timestamptz,
  reversed_by uuid references public.profiles on delete set null,
  reversed_at timestamptz,
  reversal_reason text check (reversal_reason in ('returned','mistaken')),
  unique(batch_id,position),
  unique(batch_id,from_user_id,to_user_id),
  check (from_user_id<>to_user_id),
  check (received_by is null or (received_by=to_user_id and received_at is not null)),
  check (reversed_by is null or (reversed_by=received_by and reversed_at is not null)),
  check ((reversed_at is null)=(reversal_reason is null)),
  check (reversed_at is null or received_at is not null)
);
create table private.settlement_events (
  event_id bigint generated always as identity primary key,
  batch_id uuid not null references private.settlement_batches on delete cascade,
  actor_id uuid references public.profiles on delete set null,
  operation text not null check (operation in ('open_settlement_batch','confirm_settlement_transfer',
    'request_batch_cancel','ack_batch_reversal')),
  request_id uuid not null,
  result jsonb not null,
  occurred_at timestamptz not null default clock_timestamp(),
  unique(actor_id,operation,request_id)
);
create index settlement_events_batch on private.settlement_events(batch_id,event_id);
revoke all on private.settlement_batches,private.settlement_batch_shares,private.settlement_transfers,
  private.settlement_events from public,anon,authenticated,service_role;
alter table private.settlement_batches enable row level security;
alter table private.settlement_batch_shares enable row level security;
alter table private.settlement_transfers enable row level security;
alter table private.settlement_events enable row level security;

create role batch_writer_20261221 nologin noinherit nobypassrls;
create role batch_guard_20261221 nologin noinherit nobypassrls;
grant batch_writer_20261221,batch_guard_20261221 to postgres;
grant usage on schema public,private to batch_writer_20261221,batch_guard_20261221;
grant execute on function private.settlement_actor(),public.is_trip_member(uuid),public.trip_role(uuid),
  private.lock_settlement(uuid,uuid[]),private.settlement_command(uuid,text,uuid,jsonb,jsonb)
  to batch_writer_20261221;
grant execute on function public.trip_role(uuid) to settlement_reader_20261221;
grant select on private.settlement_batches,private.settlement_batch_shares,private.settlement_transfers
  to settlement_reader_20261221,batch_writer_20261221;
grant select(id,trip_id,status,closed_at) on private.settlement_batches
  to expense_editor_20261221,receipt_writer_20261221;
grant insert,update(status,batch_version,closed_at,cancel_requested_at,cancel_requested_by,cancelled_at)
  on private.settlement_batches to batch_writer_20261221;
grant insert,update(released_at) on private.settlement_batch_shares to batch_writer_20261221;
grant insert,update(received_at,received_by,reversed_at,reversed_by,reversal_reason)
  on private.settlement_transfers to batch_writer_20261221;
grant insert on private.settlement_events to batch_writer_20261221;
grant select,insert,delete on private.settlement_expense_locks to batch_writer_20261221;
grant select(id,trip_id,visibility,settlement_status),update(settlement_status)
  on public.expenses to batch_writer_20261221;
create policy batch_read on private.settlement_batches for select
  to settlement_reader_20261221,batch_writer_20261221,expense_editor_20261221,receipt_writer_20261221
  using (public.is_trip_member(trip_id));
create policy batch_insert on private.settlement_batches for insert to batch_writer_20261221
  with check (public.trip_role(trip_id)='owner' and opened_by=private.settlement_actor());
create policy batch_progress on private.settlement_batches for update to batch_writer_20261221
  using (public.is_trip_member(trip_id)) with check (public.is_trip_member(trip_id));
create policy batch_shares_read on private.settlement_batch_shares for select
  to settlement_reader_20261221,batch_writer_20261221 using (batch_id in (select id from private.settlement_batches));
create policy batch_allocate on private.settlement_batch_shares for insert to batch_writer_20261221
  with check (debtor_id is not null and payer_id is not null and batch_id in (
    select id from private.settlement_batches where opened_by=private.settlement_actor() and batch_version=1));
create policy batch_release on private.settlement_batch_shares for update to batch_writer_20261221
  using (released_at is null and batch_id in (select id from private.settlement_batches where status='cancelled'))
  with check (released_at is not null);
create policy batch_routes_read on private.settlement_transfers for select
  to settlement_reader_20261221,batch_writer_20261221 using (batch_id in (select id from private.settlement_batches));
create policy batch_routes_insert on private.settlement_transfers for insert to batch_writer_20261221
  with check (from_user_id is not null and to_user_id is not null and batch_id in (
    select id from private.settlement_batches where opened_by=private.settlement_actor() and batch_version=1));
-- Cancellation locks every route; the only permitted UPDATE is by its recipient.
create policy batch_routes_update on private.settlement_transfers for update to batch_writer_20261221
  using (batch_id in (select id from private.settlement_batches))
  with check (to_user_id=private.settlement_actor() and received_by=to_user_id);
create policy batch_events_insert on private.settlement_events for insert to batch_writer_20261221
  with check (actor_id=private.settlement_actor() and batch_id in (select id from private.settlement_batches));
create policy batch_parent_read on public.expenses for select to batch_writer_20261221
  using (visibility='trip' and public.is_trip_member(trip_id));
create policy batch_parent_close on public.expenses for update to batch_writer_20261221
  using (visibility='trip' and public.is_trip_member(trip_id) and exists (
    select from private.settlement_expense_locks l join private.settlement_batches b on b.id=l.batch_id
    where l.expense_id=expenses.id and b.trip_id=expenses.trip_id and b.status in ('closed','cancelled')))
  with check (visibility='trip' and public.is_trip_member(trip_id));

-- M/04 already protects financial parent edits, participant writes, deletes,
-- visibility and currency apply. Extend *only* its parent status capability.
drop trigger receipt_parent_guard on public.expenses;
create trigger receipt_parent_guard before insert or update or delete on public.expenses
  for each row when (current_user not in ('receipt_writer_20261221','batch_writer_20261221'))
  execute function private.guard_receipt_parent();

-- Protect the two child money tables even from direct REST maintenance.
-- Use only IDs of locked sources. A real parent cascade sees no live parent.
grant select(expense_id,batch_id) on private.settlement_expense_locks to batch_guard_20261221;
grant select(id) on public.expenses to batch_guard_20261221;
grant select(id,expense_id) on public.expense_participants to batch_guard_20261221;
create policy batch_guard_parent on public.expenses for select to batch_guard_20261221
  using (id in (select expense_id from private.settlement_expense_locks where batch_id is not null));
create policy batch_guard_participant on public.expense_participants for select to batch_guard_20261221
  using (expense_id in (select id from public.expenses));
create function private.guard_batch_money()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
  if tg_table_name='expenses' then
    if exists(select from private.settlement_expense_locks where expense_id=old.id and batch_id is not null)
      then raise exception 'expense_locked'; end if;
  elsif tg_table_name='expense_currency_ledger' then
    if exists(select from public.expenses where id=old.expense_id) then raise exception 'expense_locked'; end if;
  elsif exists(select from public.expense_participants where id=old.expense_participant_id) then
    raise exception 'expense_locked';
  end if;
  return case when tg_op='DELETE' then old else new end;
end $$;
grant create on schema private to batch_guard_20261221;
alter function private.guard_batch_money() owner to batch_guard_20261221;
revoke create on schema private from batch_guard_20261221;
revoke all on function private.guard_batch_money() from public,anon,authenticated,service_role;
-- The remaining columns granted by S for direct PATCH. Do not prevent the
-- table owner's FK actions when a linked schedule/place disappears.
create trigger batch_attributes_guard before update of place_id,schedule_id,receipt_id,updated_at on public.expenses
  for each row when (current_user in ('authenticated','service_role') and
    (old.place_id,old.schedule_id,old.receipt_id,old.updated_at) is distinct from
    (new.place_id,new.schedule_id,new.receipt_id,new.updated_at))
  execute function private.guard_batch_money();
create trigger batch_minor_guard before update or delete on public.expense_participant_minor
  for each row execute function private.guard_batch_money();
-- Leave the confirmed_by profile FK's ON DELETE SET NULL intact.
create trigger batch_ledger_guard before delete or update of expense_id,original_amount_minor,original_currency,
  base_amount_minor,base_currency,fx_to_base,fx_kind,provider,quoted_at,rate_date,fetched_at,confirmed_at
  on public.expense_currency_ledger for each row execute function private.guard_batch_money();
create trigger batch_ledger_attribution_guard before update of confirmed_by on public.expense_currency_ledger
  for each row when (current_user in ('authenticated','service_role')
    and new.confirmed_by is distinct from old.confirmed_by)
  execute function private.guard_batch_money();

-- Keep the reviewed legacy closures from 04. A batch suppresses only its
-- original outstanding contributions, never the recorded paid/owed totals.
alter function private.settlement_scope(uuid,uuid[]) rename to settlement_scope_direct;
create function private.settlement_scope(p_trip_id uuid,p_ids uuid[] default null)
returns table(expense public.expenses,ledger public.expense_currency_ledger,
  participant public.expense_participants,amount_minor bigint,first_share boolean,
  shared boolean,outstanding boolean,reasons text[],settlement_kind text,can_confirm_direct_receipt boolean)
language sql stable security invoker set search_path=pg_catalog as $$
  -- Match the T3 forward display check on the *entire* declared set. A
  -- swap of two people's minors can preserve the sum but change the route.
  with checked as (
    select x.*,bool_or((x.expense).visibility='trip' and cardinality(x.reasons)=0 and (
      oc.exponent is null or bc.exponent is null
      or (x.expense).total_amount is distinct from (x.ledger).original_amount_minor::numeric/power(10::numeric,oc.exponent)
      or (x.expense).amount_base is distinct from (x.ledger).base_amount_minor::numeric/power(10::numeric,bc.exponent)
      or (x.participant).amount is distinct from x.amount_minor::numeric/power(10::numeric,bc.exponent)
      or (x.expense).fx_rate is distinct from (x.ledger).fx_to_base
      or ((x.ledger).original_currency=(x.ledger).base_currency)<>((x.ledger).fx_kind='same_currency')
      or ((x.ledger).fx_kind='same_currency' and (x.ledger).original_amount_minor<>(x.ledger).base_amount_minor)
    )) over(partition by (x.expense).id) as mismatch
    from private.settlement_scope_direct(p_trip_id,p_ids) x
    left join public.currency_catalog oc on oc.code=(x.ledger).original_currency and oc.active
    left join public.currency_catalog bc on bc.code=(x.ledger).base_currency and bc.active
  )
  select s.expense,s.ledger,s.participant,s.amount_minor,s.first_share,s.shared,
    s.outstanding and l.batch_id is null and not s.mismatch,
    case when s.mismatch then array_append(s.reasons,'currency_mismatch')
         when l.batch_id is not null and (b.id is null or b.status='cancelled')
           then array_append(s.reasons,'batch_source_mismatch')
         when b.status='closed' then array_remove(array_remove(s.reasons,'ambiguous_status'),'departed')
         when b.closed_at is not null then array_remove(s.reasons,'ambiguous_status')
         else s.reasons end,
    case when s.mismatch then 'review' when l.batch_id is not null then 'batch' else s.settlement_kind end,
    s.can_confirm_direct_receipt and not s.mismatch and not exists(select from private.settlement_batches
      where trip_id=p_trip_id and status in ('open','partial','cancelling','review'))
  from checked s
  left join private.settlement_expense_locks l on l.expense_id=(s.expense).id
  left join private.settlement_batches b on b.id=l.batch_id and b.trip_id=p_trip_id
$$;
revoke all on function private.settlement_scope(uuid,uuid[]) from public,anon,authenticated,service_role;
grant execute on function private.settlement_scope(uuid,uuid[]) to settlement_reader_20261221,
  expense_editor_20261221,receipt_writer_20261221;

-- Reader-only access to the base ledger; the writer gets neither private
-- expense data nor the ability to change a participant or a currency amount.
create function private.batch_sources(p_trip_id uuid)
returns table(expense_id uuid,participant_id uuid,debtor_id uuid,payer_id uuid,amount_minor bigint,original_status text)
language sql stable security definer set search_path=pg_catalog as $$
  select (s.expense).id,(s.participant).id,(s.participant).user_id,(s.expense).paid_by,
    s.amount_minor,(s.expense).settlement_status
  from private.settlement_scope(p_trip_id) s where s.outstanding
$$;
create function private.batch_versions(p_trip_id uuid)
returns table(revision bigint,viewer_revision bigint)
language sql stable security definer set search_path=pg_catalog as $$
  select revision,viewer_revision from private.settlement_version(p_trip_id)
$$;
grant create on schema private to settlement_reader_20261221;
alter function private.batch_sources(uuid) owner to settlement_reader_20261221;
alter function private.batch_versions(uuid) owner to settlement_reader_20261221;
revoke create on schema private from settlement_reader_20261221;
revoke all on function private.batch_sources(uuid),private.batch_versions(uuid)
  from public,anon,authenticated,service_role;
grant execute on function private.batch_sources(uuid),private.batch_versions(uuid) to batch_writer_20261221;

-- Compare each frozen ID (including intermediate, zero-net parties), not just
-- the two route endpoints. A missing original must never become a new debt.
create function private.batch_issue(p_batch_id uuid)
returns text language plpgsql stable security definer set search_path=pg_catalog as $$
declare b private.settlement_batches; ids uuid[]; reason text;
begin
  select * into b from private.settlement_batches where id=p_batch_id;
  if not found then return 'batch_source_mismatch'; end if;
  if b.review_reason is not null then return b.review_reason; end if;
  if not exists(select from private.settlement_version(b.trip_id)
    where base_currency=b.base_currency and exponent=b.exponent) then return 'currency_mismatch'; end if;
  select array_agg(distinct expense_id) into ids from private.settlement_batch_shares
    where batch_id=b.id and released_at is null;
  if ids is null then return 'batch_source_mismatch'; end if;
  with frozen as (
    select * from private.settlement_batch_shares where batch_id=b.id
  ), live as (
    select (s.expense).id as expense_id,(s.expense).paid_by as payer_id,
      (s.expense).settlement_status as parent_status,(s.participant).id as participant_id,
      (s.participant).user_id as debtor_id,(s.participant).settled_at,s.amount_minor,s.reasons
    from private.settlement_scope_direct(b.trip_id,ids) s where s.outstanding
  )
  select case
    when bool_or('departed'=any(l.reasons)) then 'departed'
    when bool_or(f.debtor_id is null or f.payer_id is null or f.released_at is not null
      or (f.expense_id,f.debtor_id,f.payer_id,f.amount_minor) is distinct from
        (l.expense_id,l.debtor_id,l.payer_id,l.amount_minor)
      or l.settled_at is not null or k.batch_id is distinct from b.id
      or l.parent_status is distinct from case when b.closed_at is null then f.original_status else 'settled' end
      or cardinality(case when b.closed_at is null then l.reasons else array_remove(l.reasons,'ambiguous_status') end)>0)
    then 'batch_source_mismatch' end into reason
  from frozen f full join live l using(participant_id)
    left join private.settlement_expense_locks k on k.expense_id=f.expense_id;
  return reason;
end $$;
grant create on schema private to settlement_reader_20261221;
alter function private.batch_issue(uuid) owner to settlement_reader_20261221;
revoke create on schema private from settlement_reader_20261221;
revoke all on function private.batch_issue(uuid) from public,anon,authenticated,service_role;
grant execute on function private.batch_issue(uuid) to batch_writer_20261221;

-- Greedy two-pointer match, expressed as consecutive intervals of cumulative
-- debt/credit. Both lists are sorted once (absolute net DESC, UUID ASC);
-- the next endpoint consumes the smaller residual, advancing both on ties.
create function private.batch_routes(p_balances jsonb)
returns jsonb language sql immutable security invoker set search_path=pg_catalog as $$
  with parties as (
    select user_id,net_minor<0 as debtor,abs(net_minor::numeric) as amount
    from jsonb_to_recordset(p_balances) as p(user_id uuid,net_minor bigint)
    where net_minor<>0
  ), endpoints as (
    select user_id,debtor,sum(amount) over(partition by debtor order by amount desc,user_id) as point
    from parties
  ), cuts as (
    select point,point-coalesce(lag(point) over(order by point),0) as amount,
      min(point) filter(where debtor) over remaining as debit,
      min(point) filter(where creditor) over remaining as credit
    from (select point,bool_or(debtor) as debtor,bool_or(not debtor) as creditor from endpoints group by point) bounds
    window remaining as (order by point desc rows between unbounded preceding and current row)
  )
  select coalesce(jsonb_agg(jsonb_build_object('from_user_id',d.user_id,'to_user_id',c.user_id,
      'amount_minor',x.amount::bigint::text) order by x.point),'[]'::jsonb)
  from cuts x join endpoints d on d.debtor and d.point=x.debit
    join endpoints c on not c.debtor and c.point=x.credit
$$;
revoke all on function private.batch_routes(jsonb) from public,anon,authenticated,service_role;
grant execute on function private.batch_routes(jsonb) to settlement_reader_20261221;

create function public.preview_trip_settlement(p_trip_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare book jsonb:=public.trip_settlement_snapshot(p_trip_id); pending jsonb:=book->'pending'; routes jsonb;
begin
  if book->'active_batch'<>'null'::jsonb then raise exception 'batch_active'; end if;
  if book->'complete' is distinct from 'true'::jsonb then raise exception 'settlement_incomplete'; end if;
  if coalesce((pending->>'share_count')::bigint,0)=0 then raise exception 'nothing_pending'; end if;
  routes:=private.batch_routes(pending->'balances');
  return pending||jsonb_build_object('trip_id',p_trip_id,'revision',book->'revision',
    'base_currency',book->'base_currency','exponent',book->'exponent',
    'zero_net',jsonb_array_length(routes)=0,'transfers',routes,'can_open',public.trip_role(p_trip_id)='owner');
end $$;
grant create on schema public to settlement_reader_20261221;
alter function public.preview_trip_settlement(uuid) owner to settlement_reader_20261221;
revoke create on schema public from settlement_reader_20261221;
revoke all on function public.preview_trip_settlement(uuid) from public,anon,authenticated,service_role;
grant execute on function public.preview_trip_settlement(uuid) to authenticated,batch_writer_20261221;

-- Verify actual inserted routes by user against actual inserted shares.
-- Comparing only grand totals would permit a swapped debtor/recipient.
create function private.check_batch_routes(p_batch_id uuid)
returns void language plpgsql stable security invoker set search_path=pg_catalog as $$
begin
  if exists(
    with entries as (
      select debtor_id as debtor,payer_id as creditor,amount_minor::numeric as amount
      from private.settlement_batch_shares where batch_id=p_batch_id
      union all
      select from_user_id,to_user_id,-amount_minor::numeric from private.settlement_transfers where batch_id=p_batch_id
    )
    select from entries cross join lateral (values(debtor,-amount),(creditor,amount)) p(user_id,net)
    group by p.user_id having sum(net)<>0
  ) then raise exception 'batch_balance_mismatch'; end if;
end $$;

-- A single compatibility write for every declared expense. A suppressed row
-- or changed status aborts the receipt/reversal, event and request key too.
create function private.batch_parents(b private.settlement_batches)
returns void language plpgsql security invoker set search_path=pg_catalog as $$
declare expected bigint; n bigint;
begin
  select count(distinct expense_id) into expected from private.settlement_batch_shares where batch_id=b.id;
  update public.expenses e set settlement_status=case when b.status='closed' then 'settled' else s.original_status end
  from (select distinct expense_id,original_status from private.settlement_batch_shares where batch_id=b.id) s
  where e.id=s.expense_id and e.trip_id=b.trip_id and e.visibility='trip'
    and e.settlement_status=case when b.status='closed' then s.original_status else 'settled' end;
  get diagnostics n=row_count;
  if n=0 or n<>expected then raise exception 'batch_parent_mismatch'; end if;
end $$;

-- A batch-only change must also invalidate every outstanding public cursor.
-- Profile/trip cascades do not themselves have EXECUTE on the 01 invalidator.
grant execute on function private.bump_settlement_revision(uuid,uuid) to batch_writer_20261221;
create function private.batch_changed() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  perform private.bump_settlement_revision(coalesce(new.trip_id,old.trip_id));
  return null;
end $$;
grant create on schema private to batch_writer_20261221;
alter function private.batch_changed() owner to batch_writer_20261221;
revoke create on schema private from batch_writer_20261221;
create trigger batch_changed after insert or update or delete on private.settlement_batches
  for each row execute function private.batch_changed();
revoke all on function private.batch_changed() from public,anon,authenticated,service_role;

-- Departure is derived from the live ledger, not persisted as a destructive
-- rewrite. Restoring a party must not make a pre-departure command valid again.
-- Only a fresh acceptance of an allocated party advances the batch version.
grant select(id,trip_id,status,batch_version),update(batch_version)
  on private.settlement_batches to batch_guard_20261221;
grant select(batch_id,debtor_id,payer_id,released_at) on private.settlement_batch_shares to batch_guard_20261221;
create policy batch_guard_allocations on private.settlement_batch_shares for select to batch_guard_20261221
  using (released_at is null);
create policy batch_guard_version on private.settlement_batches for select to batch_guard_20261221
  using (status<>'cancelled');
create policy batch_guard_refresh on private.settlement_batches for update to batch_guard_20261221
  using (status<>'cancelled') with check (status<>'cancelled');
create function private.revalidate_batch_member()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare bid uuid;
begin
  if tg_op='UPDATE' and (new.trip_id,new.user_id,new.status) is not distinct from
    (old.trip_id,old.user_id,old.status) then return null; end if;
  for bid in select b.id from private.settlement_batches b where b.trip_id=new.trip_id
    and b.status<>'cancelled' and exists(select from private.settlement_batch_shares s
      where s.batch_id=b.id and s.released_at is null and new.user_id in (s.debtor_id,s.payer_id))
    order by b.id for update
  loop
    update private.settlement_batches set batch_version=batch_version+1 where id=bid;
    if not found then raise exception 'batch_not_saved'; end if;
  end loop;
  return null;
end $$;
grant create on schema private to batch_guard_20261221;
alter function private.revalidate_batch_member() owner to batch_guard_20261221;
revoke create on schema private from batch_guard_20261221;
revoke all on function private.revalidate_batch_member() from public,anon,authenticated,service_role;
create trigger batch_member_accepted after insert or update of trip_id,user_id,status on public.trip_members
  for each row when (new.status='accepted') execute function private.revalidate_batch_member();

create function private.record_batch_command(b private.settlement_batches,p_operation text,p_request_id uuid,
  p_payload jsonb,p_transfer_id uuid default null,p_changed boolean default true)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare output jsonb; ids uuid[];
begin
  select array_agg(distinct expense_id order by expense_id) into ids
    from private.settlement_batch_shares where batch_id=b.id;
  if ids is null then raise exception 'batch_source_mismatch'; end if;
  select jsonb_build_object('trip_id',b.trip_id,'batch_id',b.id,'batch_version',b.batch_version::text,
    'status',b.status,'revision',revision::text,'viewer_revision',viewer_revision::text,
    'request_id',p_request_id,'transfer_id',p_transfer_id,'changed',p_changed,'affected_ids',ids)
    into strict output from private.batch_versions(b.trip_id);
  if p_changed then
    insert into private.settlement_events(batch_id,actor_id,operation,request_id,result)
      values(b.id,private.settlement_actor(),p_operation,p_request_id,output);
    if not found then raise exception 'batch_event_missing'; end if;
  end if;
  return private.settlement_command(b.trip_id,p_operation,p_request_id,p_payload,output);
end $$;
revoke all on function private.check_batch_routes(uuid),private.batch_parents(private.settlement_batches),
  private.record_batch_command(private.settlement_batches,text,uuid,jsonb,uuid,boolean)
  from public,anon,authenticated,service_role;
grant execute on function private.check_batch_routes(uuid),private.batch_parents(private.settlement_batches),
  private.record_batch_command(private.settlement_batches,text,uuid,jsonb,uuid,boolean) to batch_writer_20261221;

create function public.open_settlement_batch(p_trip_id uuid,p_expected_revision bigint,p_request_id uuid,
  p_confirm_zero_net boolean default false)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  b private.settlement_batches; proposal jsonb; prior jsonb; n bigint; zero_net boolean;
  payload jsonb:=jsonb_build_array(p_trip_id,p_expected_revision,p_confirm_zero_net);
begin
  if public.trip_role(p_trip_id) is distinct from 'owner' then raise exception 'trip_owner_required'; end if;
  if private.lock_settlement(p_trip_id,null) is distinct from 'owner' then raise exception 'trip_owner_required'; end if;
  prior:=private.settlement_command(p_trip_id,'open_settlement_batch',p_request_id,payload);
  if prior is not null then return prior; end if;
  if p_expected_revision is null or p_expected_revision<0 or p_confirm_zero_net is null then
    raise exception 'invalid_command';
  end if;
  if (select revision from private.batch_versions(p_trip_id)) is distinct from p_expected_revision then
    raise exception 'stale';
  end if;
  proposal:=public.preview_trip_settlement(p_trip_id);
  if (proposal->>'revision')::bigint is distinct from p_expected_revision then raise exception 'stale'; end if;
  zero_net:=(proposal->>'zero_net')::boolean;
  if zero_net and not p_confirm_zero_net then raise exception 'zero_net_confirmation_required'; end if;
  if not zero_net and p_confirm_zero_net then raise exception 'invalid_command'; end if;
  insert into private.settlement_batches(trip_id,source_revision,base_currency,exponent,status,opened_by,closed_at)
    values(p_trip_id,p_expected_revision,proposal->>'base_currency',(proposal->>'exponent')::smallint,
      case when zero_net then 'closed' else 'open' end,private.settlement_actor(),case when zero_net then clock_timestamp() end)
    returning * into b;
  if not found then raise exception 'batch_not_saved'; end if;
  insert into private.settlement_batch_shares(batch_id,source_revision,expense_id,participant_id,
    debtor_id,payer_id,amount_minor,original_status)
    select b.id,b.source_revision,s.* from private.batch_sources(p_trip_id) s;
  get diagnostics n=row_count;
  if n=0 or n<>(proposal->>'share_count')::bigint then raise exception 'batch_source_mismatch'; end if;
  insert into private.settlement_expense_locks(expense_id,batch_id,legacy_closed)
    select distinct expense_id,b.id,false from private.settlement_batch_shares where batch_id=b.id;
  get diagnostics n=row_count;
  if n<>(proposal->>'expense_count')::bigint then raise exception 'batch_source_mismatch'; end if;
  insert into private.settlement_transfers(batch_id,position,from_user_id,to_user_id,amount_minor)
    select b.id,ordinality,(value->>'from_user_id')::uuid,(value->>'to_user_id')::uuid,(value->>'amount_minor')::bigint
    from jsonb_array_elements(proposal->'transfers') with ordinality;
  get diagnostics n=row_count;
  if n<>jsonb_array_length(proposal->'transfers') then raise exception 'batch_route_mismatch'; end if;
  perform private.check_batch_routes(b.id);
  if zero_net then perform private.batch_parents(b); end if;
  if private.batch_issue(b.id) is not null then raise exception 'batch_source_mismatch'; end if;
  return private.record_batch_command(b,'open_settlement_batch',p_request_id,payload);
end $$;
grant create on schema public to batch_writer_20261221;
alter function public.open_settlement_batch(uuid,bigint,uuid,boolean) owner to batch_writer_20261221;
revoke create on schema public from batch_writer_20261221;
revoke all on function public.open_settlement_batch(uuid,bigint,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.open_settlement_batch(uuid,bigint,uuid,boolean) to authenticated;

create function private.release_batch(b private.settlement_batches)
returns void language plpgsql security invoker set search_path=pg_catalog as $$
declare shares bigint; parents bigint; n bigint;
begin
  if b.status<>'cancelled' or exists(select from private.settlement_transfers
      where batch_id=b.id and received_at is not null and reversed_at is null)
  then raise exception 'batch_reversal_required'; end if;
  if b.closed_at is not null then perform private.batch_parents(b); end if;
  select count(*),count(distinct expense_id) into shares,parents
    from private.settlement_batch_shares where batch_id=b.id;
  update private.settlement_batch_shares set released_at=b.cancelled_at
    where batch_id=b.id and released_at is null;
  get diagnostics n=row_count;
  if n=0 or n<>shares then raise exception 'batch_source_mismatch'; end if;
  delete from private.settlement_expense_locks where batch_id=b.id and not legacy_closed;
  get diagnostics n=row_count;
  if n<>parents then raise exception 'batch_parent_mismatch'; end if;
end $$;

-- Lookup gives only a lock address. Re-read both the role and the target
-- under trip -> members -> expenses -> participants -> batch -> routes.
create function private.transition_batch(p_operation text,p_target uuid,p_expected_batch_version bigint,
  p_request_id uuid,p_reason text default null)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare
  actor uuid:=private.settlement_actor(); tid uuid; bid uuid; target_transfer uuid; member_role text;
  b private.settlement_batches; route private.settlement_transfers; next_status text; stamp timestamptz;
  payload jsonb:=jsonb_build_array(p_target,p_expected_batch_version,p_reason); prior jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_target is null or p_request_id is null or p_expected_batch_version is null or p_expected_batch_version<1
    then raise exception 'invalid_command'; end if;
  if p_operation='request_batch_cancel' then
    select trip_id,id into tid,bid from private.settlement_batches where id=p_target;
    if not found or public.trip_role(tid) is distinct from 'owner' then raise exception 'trip_owner_required'; end if;
  elsif p_operation in ('confirm_settlement_transfer','ack_batch_reversal') then
    select parent.trip_id,parent.id,t.id into tid,bid,target_transfer from private.settlement_transfers t
      join private.settlement_batches parent on parent.id=t.batch_id where t.id=p_target and t.to_user_id=actor;
    if not found then raise exception 'transfer_denied'; end if;
  else raise exception 'invalid_command';
  end if;
  member_role:=private.lock_settlement(tid,null);
  select * into b from private.settlement_batches where id=bid and trip_id=tid for update;
  if not found then raise exception 'batch_not_found'; end if;
  perform from private.settlement_transfers where batch_id=bid order by id for update;
  if target_transfer is null then
    if member_role is distinct from 'owner' then raise exception 'trip_owner_required'; end if;
  else
    select * into route from private.settlement_transfers
      where batch_id=bid and id=target_transfer and to_user_id=actor;
    if not found then raise exception 'transfer_denied'; end if;
  end if;
  prior:=private.settlement_command(tid,p_operation,p_request_id,payload);
  if prior is not null then return prior; end if;
  if b.batch_version<>p_expected_batch_version then raise exception 'stale'; end if;
  if b.status='cancelled' then raise exception 'batch_state'; end if;
  if private.batch_issue(b.id) is not null then raise exception 'batch_review'; end if;
  stamp:=clock_timestamp();
  case p_operation
    when 'confirm_settlement_transfer' then
      if b.status not in ('open','partial','closed') then raise exception 'batch_state'; end if;
      if route.received_at is not null then
        return private.record_batch_command(b,p_operation,p_request_id,payload,target_transfer,false);
      end if;
      if b.status='closed' then raise exception 'batch_state'; end if;
      update private.settlement_transfers set received_at=stamp,received_by=actor
        where id=route.id and batch_id=bid and to_user_id=actor and received_at is null;
      if not found then raise exception 'transfer_not_saved'; end if;
      next_status:=case when exists(select from private.settlement_transfers
        where batch_id=bid and received_at is null) then 'partial' else 'closed' end;
    when 'request_batch_cancel' then
      if b.status not in ('open','partial','closed') then raise exception 'batch_state'; end if;
      if exists(select from private.settlement_batches where trip_id=tid and id<>bid
        and status in ('open','partial','cancelling','review')) then raise exception 'batch_active'; end if;
      next_status:=case when exists(select from private.settlement_transfers
        where batch_id=bid and received_at is not null) then 'cancelling' else 'cancelled' end;
    when 'ack_batch_reversal' then
      if p_reason is null or p_reason not in ('returned','mistaken') then raise exception 'invalid_reversal'; end if;
      if b.status<>'cancelling' or route.received_at is null or route.received_by is distinct from actor
        or route.reversed_at is not null then raise exception 'batch_state'; end if;
      update private.settlement_transfers set reversed_at=stamp,reversed_by=actor,reversal_reason=p_reason
        where id=route.id and batch_id=bid and to_user_id=actor and received_by=actor and reversed_at is null;
      if not found then raise exception 'transfer_not_saved'; end if;
      next_status:=case when exists(select from private.settlement_transfers
        where batch_id=bid and received_at is not null and reversed_at is null)
        then 'cancelling' else 'cancelled' end;
  end case;
  update private.settlement_batches set status=next_status,batch_version=batch_version+1,
    closed_at=case when next_status='closed' then stamp else closed_at end,
    cancel_requested_by=case when p_operation='request_batch_cancel' then actor else cancel_requested_by end,
    cancel_requested_at=case when p_operation='request_batch_cancel' then stamp else cancel_requested_at end,
    cancelled_at=case when next_status='cancelled' then stamp end
    where id=bid and trip_id=tid and batch_version=p_expected_batch_version returning * into b;
  if not found then raise exception 'stale'; end if;
  if next_status='closed' then
    perform private.batch_parents(b);
  elsif next_status='cancelled' then
    perform private.release_batch(b);
  end if;
  return private.record_batch_command(b,p_operation,p_request_id,payload,target_transfer);
end $$;
revoke all on function private.release_batch(private.settlement_batches),
  private.transition_batch(text,uuid,bigint,uuid,text) from public,anon,authenticated,service_role;
grant execute on function private.release_batch(private.settlement_batches),
  private.transition_batch(text,uuid,bigint,uuid,text) to batch_writer_20261221;

create function public.confirm_settlement_transfer(p_transfer_id uuid,p_expected_batch_version bigint,p_request_id uuid)
returns jsonb language sql volatile security definer set search_path=pg_catalog as $$
  select private.transition_batch('confirm_settlement_transfer',p_transfer_id,p_expected_batch_version,p_request_id)
$$;
create function public.request_batch_cancel(p_batch_id uuid,p_expected_batch_version bigint,p_request_id uuid)
returns jsonb language sql volatile security definer set search_path=pg_catalog as $$
  select private.transition_batch('request_batch_cancel',p_batch_id,p_expected_batch_version,p_request_id)
$$;
create function public.ack_batch_reversal(p_transfer_id uuid,p_expected_batch_version bigint,p_request_id uuid,p_reason text)
returns jsonb language sql volatile security definer set search_path=pg_catalog as $$
  select private.transition_batch('ack_batch_reversal',p_transfer_id,p_expected_batch_version,p_request_id,p_reason)
$$;
grant create on schema public to batch_writer_20261221;
alter function public.confirm_settlement_transfer(uuid,bigint,uuid) owner to batch_writer_20261221;
alter function public.request_batch_cancel(uuid,bigint,uuid) owner to batch_writer_20261221;
alter function public.ack_batch_reversal(uuid,bigint,uuid,text) owner to batch_writer_20261221;
revoke create on schema public from batch_writer_20261221;
revoke all on function public.confirm_settlement_transfer(uuid,bigint,uuid),
  public.request_batch_cancel(uuid,bigint,uuid),public.ack_batch_reversal(uuid,bigint,uuid,text)
  from public,anon,authenticated,service_role;
grant execute on function public.confirm_settlement_transfer(uuid,bigint,uuid),
  public.request_batch_cancel(uuid,bigint,uuid),public.ack_batch_reversal(uuid,bigint,uuid,text)
  to authenticated;

-- One public snapshot, two disjoint scopes: fixed unreceived transfers and
-- unallocated shares. Never net a newly entered expense against an old route.
create function private.batch_pending(p_trip_id uuid)
returns jsonb language sql stable security invoker set search_path=pg_catalog as $$
  with source as materialized (select * from private.batch_sources(p_trip_id)), totals as (
    select array_agg(distinct expense_id order by expense_id) as ids,count(distinct expense_id) as expenses,
      count(*) as shares,coalesce(sum(amount_minor),0)::bigint as amount from source
  ), balances as (
    select user_id,sum(paid)::bigint::text as paid_minor,sum(owed)::bigint::text as owed_minor,
      (sum(paid)-sum(owed))::bigint::text as net_minor from source
    cross join lateral (values(payer_id,amount_minor,0::bigint),(debtor_id,0::bigint,amount_minor)) p(user_id,paid,owed)
    group by user_id
  )
  select jsonb_build_object('expense_ids',coalesce(ids,'{}'::uuid[]),'expense_count',expenses,
    'share_count',shares,'outstanding_minor',amount::text,
    'balances',coalesce((select jsonb_agg(b order by user_id) from balances b),'[]'::jsonb))
  from totals
$$;

-- Only active batches may issue instructions. History keeps immutable routes
-- and both actors/timestamps; there is no new allocation during cancellation.
create function private.batch_views(p_trip_id uuid,p_ids uuid[] default null)
returns table(batch_id uuid,active boolean,opened_at timestamptz,payload jsonb)
language sql stable security invoker set search_path=pg_catalog as $$
  with candidates as materialized (
    select b.*,b.status in ('open','partial','cancelling','review') as active,
      case when b.status<>'cancelled' then private.batch_issue(b.id) end as issue
    from private.settlement_batches b where b.trip_id=p_trip_id and (p_ids is null or exists(
      select from private.settlement_batch_shares s where s.batch_id=b.id and s.expense_id=any(p_ids)))
  ), amounts as (
    select s.batch_id,array_agg(distinct s.expense_id order by s.expense_id) as ids,
      count(*) as shares,sum(s.amount_minor)::bigint as total
    from private.settlement_batch_shares s join candidates c on c.id=s.batch_id group by s.batch_id
  ), routes as (
    select t.batch_id,t.position,t.received_at is null and c.issue is null and c.status in ('open','partial') as payable,
      jsonb_build_object('transfer_id',t.id,'from_user_id',t.from_user_id,'to_user_id',t.to_user_id,
        'amount_minor',t.amount_minor::text,'received_by',t.received_by,'received_at',t.received_at,
        'reversed_by',t.reversed_by,'reversed_at',t.reversed_at,'reversal_reason',t.reversal_reason,
        'can_confirm',c.issue is null and c.status in ('open','partial') and t.received_at is null
          and t.to_user_id is not distinct from private.settlement_actor(),
        'can_reverse',c.issue is null and c.status='cancelling' and t.received_at is not null
          and t.reversed_at is null and t.received_by is not distinct from private.settlement_actor()) as route
    from private.settlement_transfers t join candidates c on c.id=t.batch_id
  ), grouped as (
    select r.batch_id,jsonb_agg(route order by position) as history,
      jsonb_agg(route order by position) filter(where payable) as remaining from routes r group by r.batch_id
  )
  select c.id,c.active,c.opened_at,jsonb_build_object(
    'batch_id',c.id,'trip_id',c.trip_id,'source_revision',c.source_revision::text,'batch_version',c.batch_version::text,
    'status',case when c.active and c.issue is not null then 'review' else c.status end,'review_reason',c.issue,
    'base_currency',c.base_currency,'exponent',c.exponent,'opened_by',c.opened_by,'opened_at',c.opened_at,
    'closed_at',c.closed_at,'cancel_requested_by',c.cancel_requested_by,'cancel_requested_at',c.cancel_requested_at,
    'cancelled_at',c.cancelled_at,'expense_ids',a.ids,'expense_count',cardinality(a.ids),'share_count',a.shares,
    'outstanding_minor',a.total::text,'transfers',coalesce(g.history,'[]'::jsonb),
    'remaining_transfers',coalesce(g.remaining,'[]'::jsonb),
    'can_cancel',c.issue is null and c.status in ('open','partial','closed')
      and public.trip_role(c.trip_id)='owner' and not exists(select from private.settlement_batches other
        where other.trip_id=c.trip_id and other.id<>c.id and other.status in ('open','partial','cancelling','review')))
  from candidates c join amounts a on a.batch_id=c.id left join grouped g on g.batch_id=c.id
$$;
revoke all on function private.batch_pending(uuid),private.batch_views(uuid,uuid[])
  from public,anon,authenticated,service_role;
grant execute on function private.batch_pending(uuid),private.batch_views(uuid,uuid[]) to settlement_reader_20261221;

-- Move the unchanged 01 aggregation behind the same restricted owner. Keep
-- 04's explicit RPC grant for the direct receipt transaction on the wrapper.
grant create on schema private,public to settlement_reader_20261221;
alter function public.trip_settlement_snapshot(uuid) set schema private;
revoke all on function private.trip_settlement_snapshot(uuid)
  from public,anon,authenticated,service_role,receipt_writer_20261221;
create function public.trip_settlement_snapshot(p_trip_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  book jsonb:=private.trip_settlement_snapshot(p_trip_id); current_batch jsonb; history jsonb;
  remaining jsonb; issues jsonb;
begin
  select (jsonb_agg(v.payload) filter(where v.active))->0,
    coalesce(jsonb_agg(v.payload order by v.opened_at desc,v.batch_id) filter(where not v.active),'[]'::jsonb)
    into current_batch,history from private.batch_views(p_trip_id) v;
  if current_batch is not null then
    with fixed as (
      select user_id,sum(net)::bigint as amount from private.settlement_transfers t
        cross join lateral (values(t.from_user_id,-t.amount_minor),(t.to_user_id,t.amount_minor)) p(user_id,net)
      where t.batch_id=(current_batch->>'batch_id')::uuid and t.received_at is null group by user_id
    )
    select coalesce(jsonb_agg(value||jsonb_build_object('net_minor',coalesce(f.amount,0)::text)
      order by value->>'user_id'),'[]'::jsonb) into remaining from jsonb_array_elements(book->'balances')
      left join fixed f on f.user_id=(value->>'user_id')::uuid;
    book:=book||jsonb_build_object('balances',remaining);
    if current_batch->>'status'='review' then
      select jsonb_agg(distinct value order by value) into issues
        from jsonb_array_elements_text((book->'reasons')||jsonb_build_array(current_batch->>'review_reason'));
      book:=book||jsonb_build_object('complete',false,'reasons',issues);
    end if;
  end if;
  return book||jsonb_build_object('pending',private.batch_pending(p_trip_id),
    'active_batch',current_batch,'batch_history',history);
end $$;
alter function public.trip_settlement_snapshot(uuid) owner to settlement_reader_20261221;
revoke create on schema private,public from settlement_reader_20261221;
revoke all on function public.trip_settlement_snapshot(uuid) from public,anon,authenticated,service_role;
grant execute on function public.trip_settlement_snapshot(uuid) to authenticated,receipt_writer_20261221;

-- Both page and detail use these rows. Keep the strict participant/share/FX
-- wire objects unchanged. A past cancelled source can later be private.
alter function private.settlement_rows(uuid,uuid[]) rename to settlement_rows_direct;
create function private.settlement_rows(p_trip_id uuid,p_ids uuid[])
returns table(expense_date date,id uuid,payload jsonb)
language sql stable security invoker set search_path=pg_catalog as $$
  with views as materialized (
    select * from private.batch_views(p_trip_id,p_ids)
  ), refs as (
    select s.expense_id,s.batch_id,v.opened_at,
      (v.payload-array['expense_ids','remaining_transfers'])||jsonb_build_object(
        'participant_ids',jsonb_agg(s.participant_id order by s.participant_id)) as ref
    from private.settlement_batch_shares s join views v on v.batch_id=s.batch_id
    where s.expense_id=any(p_ids) group by s.expense_id,s.batch_id,v.opened_at,v.payload
  ), histories as (
    select r.expense_id,jsonb_agg(r.ref order by r.opened_at desc,r.batch_id) as history
    from refs r group by r.expense_id
  )
  select r.expense_date,r.id,r.payload||jsonb_build_object('batch_id',l.batch_id,'batch',x.ref,
    'batch_history',coalesce(h.history,'[]'::jsonb),
    'waiting',r.payload->>'settlement_kind'='open' and exists(select from private.settlement_batches
      where trip_id=p_trip_id and status in ('open','partial','cancelling','review')))
  from private.settlement_rows_direct(p_trip_id,p_ids) r
  left join private.settlement_expense_locks l on l.expense_id=r.id
  left join refs x on x.expense_id=r.id and x.batch_id=l.batch_id
  left join histories h on h.expense_id=r.id and r.payload->>'visibility'='trip'
$$;
revoke all on function private.settlement_rows(uuid,uuid[]) from public,anon,authenticated,service_role;
grant execute on function private.settlement_rows(uuid,uuid[]) to settlement_reader_20261221;

commit;
