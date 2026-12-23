-- Install the erasure capability, its read guards and worker fences atomically.
begin;

-- A paid_by FK repaired to created_by is attribution only, never a new debt.
-- Keep this marker independent of the current allocation and legacy closure.
create table private.erased_expense_sources (
  expense_id uuid primary key references public.expenses on delete cascade
);
revoke all on private.erased_expense_sources from public,anon,authenticated,service_role;
grant select on private.erased_expense_sources to settlement_reader_20261221,
  receipt_writer_20261221,expense_editor_20261221;

alter function private.settlement_scope_unreviewed(uuid,uuid[]) rename to settlement_scope_original;
create function private.settlement_scope_unreviewed(p_trip_id uuid,p_ids uuid[] default null)
returns table(expense public.expenses,ledger public.expense_currency_ledger,
  participant public.expense_participants,amount_minor bigint,first_share boolean,
  shared boolean,outstanding boolean,reasons text[],settlement_kind text,can_confirm_direct_receipt boolean)
language sql stable security invoker set search_path=pg_catalog as $$
  select s.expense,s.ledger,s.participant,s.amount_minor,s.first_share,s.shared,
    s.outstanding and q.expense_id is null,
    case when q.expense_id is not null and not (s.reasons && array['sum_mismatch','missing_minor','legacy'])
      then array_append(s.reasons,'account_erased') else s.reasons end,
    case when q.expense_id is not null then 'review' else s.settlement_kind end,
    s.can_confirm_direct_receipt and q.expense_id is null
  from private.settlement_scope_original(p_trip_id,p_ids) s
  left join private.erased_expense_sources q on q.expense_id=(s.expense).id and s.shared
    -- A currently allocated source is already excluded by 06. Its own
    -- review_reason freezes reversal; do not poison unrelated future batches
    -- when only the recipient of a closed route was anonymised. Missing
    -- actual shares still propagate their original sum_mismatch.
    and not exists(select from private.settlement_expense_locks l
      where l.expense_id=(s.expense).id and l.batch_id is not null)
$$;
revoke all on function private.settlement_scope_unreviewed(uuid,uuid[]) from public,anon,authenticated,service_role;
grant execute on function private.settlement_scope_unreviewed(uuid,uuid[]) to settlement_reader_20261221,
  receipt_writer_20261221,expense_editor_20261221;

alter function private.expense_frozen(public.expenses) rename to expense_frozen_before_erasure;
create function private.expense_frozen(e public.expenses)
returns boolean language sql stable security invoker set search_path=pg_catalog as $$
  select exists(select from private.erased_expense_sources where expense_id=e.id)
    or private.expense_frozen_before_erasure(e)
$$;
revoke all on function private.expense_frozen(public.expenses) from public,anon,authenticated,service_role;
grant execute on function private.expense_frozen(public.expenses) to expense_editor_20261221;

-- The old currency writer also handles user-initiated re-splits, so never
-- exempt that role from the receipt guard. Only this one RPC can be the eraser.
create role expense_eraser_20261221 nologin noinherit nobypassrls;
grant expense_eraser_20261221 to postgres;
grant usage on schema public,private to expense_eraser_20261221;
grant select(id,created_by,paid_by,memo),update(paid_by,memo,updated_at),delete on public.expenses to expense_eraser_20261221;
grant select(user_id),delete on public.expense_participants to expense_eraser_20261221;
-- A transaction-local capability, not a queue. The lock owner creates it;
-- reconciliation consumes it before return. No committed subject records,
-- caller-settable session variables, or access outside that transaction.
create table private.expense_erasure_scope (
  transaction_id xid8 primary key, target uuid not null, parents uuid[] not null
);
revoke all on private.expense_erasure_scope from public,anon,authenticated,service_role;
grant select,delete on private.expense_erasure_scope to expense_eraser_20261221;
create policy erasure_parent_read on public.expenses for select to expense_eraser_20261221
  using(id in (select unnest(parents) from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy erasure_parent_delete on public.expenses for delete to expense_eraser_20261221
  using(created_by=(select target from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy erasure_parent_repair on public.expenses for update to expense_eraser_20261221
  using(id in (select unnest(parents) from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy erasure_share_read on public.expense_participants for select to expense_eraser_20261221
  using(user_id=(select target from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy erasure_share_delete on public.expense_participants for delete to expense_eraser_20261221
  using(user_id=(select target from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));

drop trigger receipt_parent_guard on public.expenses;
create trigger receipt_parent_guard before insert or update or delete on public.expenses
  for each row when (current_user not in ('receipt_writer_20261221','batch_writer_20261221','expense_eraser_20261221'))
  execute function private.guard_receipt_parent();
drop trigger receipt_share_guard on public.expense_participants;
create trigger receipt_share_guard before insert or update or delete on public.expense_participants
  for each row when (current_user not in ('receipt_writer_20261221','expense_eraser_20261221'))
  execute function private.guard_receipt_share();
drop trigger expense_currency_participant_guard on public.expense_participants;
create trigger expense_currency_participant_guard before insert or update or delete on public.expense_participants
  for each row when (current_user not in ('expense_editor_20261221','expense_eraser_20261221'))
  execute function private.guard_currency_participant();
drop function private.delete_erased_currency_participants(uuid);

-- Keep the actor/key uniqueness contract without retaining free-form key text.
-- Rebuild the existing text key and its index together: an old opaque key may
-- itself look like a fingerprint. Never interpret that spelling as pre-hashed.
create function private.expense_request_marker(actor uuid, raw_key text)
returns text language sql immutable strict security invoker set search_path=pg_catalog as $$
  select encode(sha256(uuid_send(actor) || convert_to(raw_key,'UTF8')),'hex')
$$;
revoke all on function private.expense_request_marker(uuid,text) from public,anon,authenticated,service_role;

-- Preserve opaque text and standalone app request UUIDs. Reserve a disjoint
-- spelling for redacted labels: a client supplying that spelling as raw text
-- gets its own marker, never the request it happens to resemble.
create function private.draft_request_key(actor uuid, raw_key text)
returns text language sql immutable strict security invoker set search_path=pg_catalog as $$
  select case when raw_key ~ '^sha256:[0-9a-f]{64}$' or
    (length(raw_key)>36 and raw_key ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')
    then 'sha256:' || private.expense_request_marker(actor,raw_key) else raw_key end
$$;
revoke all on function private.draft_request_key(uuid,text) from public,anon,authenticated,service_role;

alter table private.currency_expense_idempotency alter column idempotency_key type text
  using private.expense_request_marker(created_by,idempotency_key);
alter table public.expense_currency_drafts alter column idempotency_key type text
  using private.draft_request_key(created_by,idempotency_key);

-- Both RPCs enter the same V validation/locking path with a canonical
-- marker. The original private writer already compares and stores it verbatim.
create function private.create_marked_expense_v2(
  p_trip_id uuid, p_schedule_id uuid, p_place_id uuid, p_title text,
  p_original_amount_minor bigint, p_original_currency text,
  p_base_amount_minor bigint, p_fx_to_base numeric, p_fx_kind text,
  p_provider text, p_quoted_at timestamptz, p_rate_date date, p_fetched_at timestamptz,
  p_paid_by uuid, p_expense_date date, p_memo text, p_usage_type text,
  p_participant_ids uuid[], p_participant_amounts_minor bigint[],
  p_marker text
) returns uuid language plpgsql security invoker set search_path = pg_catalog, public, private as $$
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
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(actor::text || ':expense-v2:' || p_marker, 0));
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
    p_paid_by,p_expense_date,p_memo,p_usage_type,p_participant_ids,p_participant_amounts_minor,actor,p_marker,payload);
end $$;
revoke all on function private.create_marked_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],text)
  from public,anon,authenticated,service_role;

create or replace function public.create_expense_v2(
  p_trip_id uuid, p_schedule_id uuid, p_place_id uuid, p_title text,
  p_original_amount_minor bigint, p_original_currency text,
  p_base_amount_minor bigint, p_fx_to_base numeric, p_fx_kind text,
  p_provider text, p_quoted_at timestamptz, p_rate_date date, p_fetched_at timestamptz,
  p_paid_by uuid, p_expense_date date, p_memo text, p_usage_type text,
  p_participant_ids uuid[], p_participant_amounts_minor bigint[], p_idempotency_key text
) returns uuid language plpgsql security definer set search_path = pg_catalog, public, private as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if nullif(btrim(p_idempotency_key),'') is null then raise exception 'idempotency_key_invalid'; end if;
  return private.create_marked_expense_v2(p_trip_id,p_schedule_id,p_place_id,p_title,p_original_amount_minor,
    p_original_currency,p_base_amount_minor,p_fx_to_base,p_fx_kind,p_provider,p_quoted_at,p_rate_date,p_fetched_at,
    p_paid_by,p_expense_date,p_memo,p_usage_type,p_participant_ids,p_participant_amounts_minor,
    private.expense_request_marker(actor,p_idempotency_key));
end $$;

create or replace function public.save_expense_currency_draft(
  p_trip_id uuid,p_schedule_id uuid,p_place_id uuid,p_title text,p_original_amount_minor bigint,
  p_original_currency text,p_paid_by uuid,p_expense_date date,p_memo text,p_usage_type text,
  p_participant_ids uuid[],p_idempotency_key text
) returns uuid language plpgsql security definer set search_path = pg_catalog, public as $$
declare actor uuid:=auth.uid(); result_id uuid; existing public.expense_currency_drafts%rowtype; member_id uuid; actor_role text;
  stored_key text;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'idempotency_key_invalid'; end if;
  stored_key := private.draft_request_key(actor,p_idempotency_key);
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
  select * into existing from public.expense_currency_drafts where created_by=actor and
    idempotency_key in (stored_key,'sha256:' || private.expense_request_marker(actor,p_idempotency_key));
  if found then
    if (existing.trip_id,existing.schedule_id,existing.place_id,existing.title,existing.total_amount_minor,existing.currency,existing.paid_by,existing.expense_date,existing.memo,existing.usage_type,existing.participant_ids)
      is distinct from (p_trip_id,p_schedule_id,p_place_id,p_title,p_original_amount_minor,p_original_currency,p_paid_by,p_expense_date,p_memo,p_usage_type,p_participant_ids) then raise exception 'idempotency_conflict'; end if;
    return existing.id;
  end if;
  insert into public.expense_currency_drafts(trip_id,schedule_id,place_id,title,total_amount_minor,currency,paid_by,expense_date,memo,usage_type,participant_ids,created_by,idempotency_key)
  values(p_trip_id,p_schedule_id,p_place_id,p_title,p_original_amount_minor,p_original_currency,p_paid_by,p_expense_date,p_memo,p_usage_type,p_participant_ids,actor,stored_key)
  returning id into result_id;
  return result_id;
end $$;

create or replace function public.finalize_expense_currency_draft(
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
  result_id := private.create_marked_expense_v2(draft.trip_id,draft.schedule_id,draft.place_id,draft.title,draft.total_amount_minor,
    draft.currency,p_base_amount_minor,p_fx_to_base,p_fx_kind,p_provider,p_quoted_at,p_rate_date,p_fetched_at,
    draft.paid_by,draft.expense_date,draft.memo,draft.usage_type,draft.participant_ids,p_participant_amounts_minor,
    case when draft.idempotency_key ~ '^sha256:[0-9a-f]{64}$' then substr(draft.idempotency_key,8)
      else private.expense_request_marker(actor,draft.idempotency_key) end);
  perform private.delete_finalized_draft(p_draft_id,result_id);
  return result_id;
end $$;

-- Internal cross-trip lock and redaction phase. Neither a JWT claim nor a
-- transaction setting grants access. Lock all current memberships as well as
-- historical sources: a former member need not still have a membership.
create function private.prepare_expense_erasure(subject uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
declare tids uuid[]; affected uuid[]; bid uuid;
begin
  select array_agg(distinct trip_id) into tids from (
    select trip_id from public.trip_members where user_id=subject
    union all select id from public.trips where description ilike '%'||subject::text||'%'
      and private.try_json_object(description)->>'treasurerId' ilike subject::text
    union all select e.trip_id from public.expenses e where subject in (e.paid_by,e.created_by)
      or e.memo ilike '%'||subject::text||'%'
      or exists(select from public.expense_participants p where p.expense_id=e.id and p.user_id=subject)
    union all select trip_id from public.expense_currency_drafts
      where subject in (created_by,paid_by) or subject=any(participant_ids)
    union all select b.trip_id from private.settlement_batches b join private.settlement_batch_shares s
      on s.batch_id=b.id where subject in (s.debtor_id,s.payer_id)
  ) trips;
  perform from public.trips where id=any(tids) order by id for update;
  perform from public.trip_members where trip_id=any(tids) order by trip_id,user_id for update;
  perform from public.expenses where trip_id=any(tids) order by id for update;
  perform from public.expense_participants p join public.expenses e on e.id=p.expense_id
    where e.trip_id=any(tids) order by p.id for update of p;
  select array_agg(e.id) into affected from public.expenses e where e.trip_id=any(tids) and
    (subject in (e.paid_by,e.created_by) or exists(select from public.expense_participants p
      left join public.expense_participant_minor m on m.expense_participant_id=p.id
      where p.expense_id=e.id and p.user_id=subject and (m.amount_minor>0 or p.amount>0)));
  perform from private.settlement_batches where trip_id=any(tids) order by id for update;
  perform from private.settlement_transfers t join private.settlement_batches b on b.id=t.batch_id
    where b.trip_id=any(tids) order by t.id for update of t;
  for bid in select b.id from private.settlement_batches b where b.trip_id=any(tids)
    and b.status not in ('cancelled','review') and b.review_reason is null and exists(
      select from private.settlement_batch_shares s where s.batch_id=b.id and s.released_at is null
        and (subject in (s.payer_id,s.debtor_id) or s.expense_id=any(affected)))
  loop
    update private.settlement_batches set status=case when status='closed' then status else 'review' end,
      review_reason='account_erased',batch_version=batch_version+1 where id=bid;
    if not found then raise exception 'batch_not_saved'; end if;
  end loop;
  insert into private.erased_expense_sources
    select id from public.expenses where id=any(affected) and created_by<>subject
      and visibility='trip' and usage_type='shared' on conflict do nothing;
  if exists(select from public.expenses e where e.id=any(affected) and e.created_by<>subject
      and e.visibility='trip' and e.usage_type='shared'
      and not exists(select from private.erased_expense_sources q where q.expense_id=e.id))
    then raise exception 'expense_erasure_incomplete'; end if;

  update public.trips set description=(private.try_json_object(description)-'treasurerId')::text,
    updated_at=clock_timestamp() where id=any(tids)
    and private.try_json_object(description)->>'treasurerId' ilike subject::text;

  -- Invalidate proposals containing a personal snapshot, not the live ledger.
  delete from public.base_currency_change_reviews r where r.created_by=subject
    or exists(select from public.base_currency_change_review_expenses x where x.review_id=r.id
      and x.expense_snapshot::text ilike '%'||subject::text||'%')
    or exists(select from public.base_currency_change_review_participants x where x.review_id=r.id
      and x.user_id=subject);
  delete from public.expense_currency_drafts where subject in (created_by,paid_by)
    or subject=any(participant_ids) or memo ilike '%'||subject::text||'%';
  -- A standalone request UUID can itself turn out to be the subject.
  update public.expense_currency_drafts
    set idempotency_key='sha256:' || private.expense_request_marker(created_by,idempotency_key)
    where idempotency_key ilike '%'||subject::text||'%';
  -- Preserve the uniqueness tombstone for other actors' keys. A replay
  -- cannot match a redacted payload and silently create another expense.
  delete from private.currency_expense_idempotency where created_by=subject;
  update private.currency_expense_idempotency set payload='{}'
    where payload::text ilike '%'||subject::text||'%';
  if exists(select from public.expense_currency_drafts where subject in (created_by,paid_by)
      or subject=any(participant_ids) or memo ilike '%'||subject::text||'%'
      or idempotency_key ilike '%'||subject::text||'%')
    or exists(select from public.trips where id=any(tids)
      and private.try_json_object(description)->>'treasurerId' ilike subject::text)
    or exists(select from private.currency_expense_idempotency where created_by=subject
      or idempotency_key ilike '%'||subject::text||'%' or payload::text ilike '%'||subject::text||'%')
    then raise exception 'expense_erasure_incomplete'; end if;
  insert into private.expense_erasure_scope values(pg_current_xact_id(),subject,array(
    select id from public.expenses where trip_id=any(tids)
      and (subject in (paid_by,created_by) or memo ilike '%'||subject::text||'%')));
  if not found then raise exception 'expense_erasure_incomplete'; end if;
end $$;
revoke all on function private.prepare_expense_erasure(uuid) from public,anon,authenticated,service_role;
grant execute on function private.prepare_expense_erasure(uuid),private.try_json_object(text) to expense_eraser_20261221;

create or replace function public.reconcile_account_erasure_expenses(p_subject_id uuid)
returns boolean language plpgsql security definer set search_path=pg_catalog, public as $$
begin
  if p_subject_id is null then raise exception 'subject_required'; end if;
  perform private.prepare_expense_erasure(p_subject_id);
  delete from public.expenses where created_by=p_subject_id;
  delete from public.expense_participants where user_id=p_subject_id;
  update public.expenses set paid_by=case when paid_by=p_subject_id then created_by else paid_by end,
    memo=regexp_replace(case when jsonb_typeof(private.try_json_object(memo)->'settledSplits')='object'
      then (private.try_json_object(memo)#-array['settledSplits',p_subject_id::text])::text
      else memo end,p_subject_id::text,'erased','gi'),updated_at=clock_timestamp()
    where paid_by=p_subject_id or memo ilike '%'||p_subject_id::text||'%';
  if exists(select from public.expenses where p_subject_id in (paid_by,created_by)
      or memo ilike '%'||p_subject_id::text||'%')
    or exists(select from public.expense_participants where user_id=p_subject_id)
    then raise exception 'expense_erasure_incomplete'; end if;
  delete from private.expense_erasure_scope where transaction_id=pg_current_xact_id() and target=p_subject_id;
  if not found then raise exception 'expense_erasure_incomplete'; end if;
  return true;
end $$;
grant create on schema public to expense_eraser_20261221;
alter function public.reconcile_account_erasure_expenses(uuid) owner to expense_eraser_20261221;
revoke create on schema public from expense_eraser_20261221;
revoke all on function public.reconcile_account_erasure_expenses(uuid) from public,anon,authenticated,service_role;
grant execute on function public.reconcile_account_erasure_expenses(uuid) to service_role;

-- Edge cancels worker I/O at 120s. A missed heartbeat must outlive that
-- entire window. Polling/request_trip_deletion touches updated_at, not expiry.
alter table private.trip_deletion_jobs add column attempt integer not null default 0 check(attempt>=0),
  add column lease_until timestamptz;
alter table private.account_erasure_jobs add column attempt integer not null default 0 check(attempt>=0),
  add column lease_until timestamptz;
update private.trip_deletion_jobs set lease_until=clock_timestamp()+interval '3 minutes' where status='running';
update private.account_erasure_jobs set lease_until=clock_timestamp()+interval '3 minutes' where status='running';

create role trip_claim_20261221 nologin noinherit nobypassrls;
grant trip_claim_20261221 to postgres;
grant usage on schema public,private to trip_claim_20261221;
grant execute on function private.settlement_actor(),public.trip_role(uuid),public.is_trip_member(uuid),
  private.reconcile_terminal_trip_deletion(uuid,uuid) to trip_claim_20261221;
grant select(id),update(id) on public.trips to trip_claim_20261221;
grant select(trip_id,user_id,role,status),update(id) on public.trip_members to trip_claim_20261221;
create policy claim_owner_trip on public.trips for select to trip_claim_20261221 using(public.trip_role(id)='owner');
create policy claim_lock_trip on public.trips for update to trip_claim_20261221
  using(public.trip_role(id)='owner') with check(false);
create policy claim_lock_only on public.trips as restrictive for update to trip_claim_20261221
  using(public.trip_role(id)='owner') with check(false);
create policy claim_lock_owner on public.trip_members for update to trip_claim_20261221
  using(user_id=private.settlement_actor() and status='accepted' and role='owner') with check(false);
grant select,insert(trip_id,requested_by,idempotency_key),update(status,attempt,lease_until,updated_at)
  on private.trip_deletion_jobs to trip_claim_20261221;
alter table private.trip_deletion_jobs enable row level security;
create policy claim_visible_jobs on private.trip_deletion_jobs for select to trip_claim_20261221
  using(requested_by=private.settlement_actor() or public.trip_role(trip_id)='owner');
create policy claim_own_job on private.trip_deletion_jobs for insert to trip_claim_20261221
  with check(requested_by=private.settlement_actor() and public.trip_role(trip_id)='owner');
create policy claim_own_attempt on private.trip_deletion_jobs for update to trip_claim_20261221
  using(requested_by=private.settlement_actor())
  with check(requested_by=private.settlement_actor() and public.trip_role(trip_id)='owner');

-- RLS hiding a trip is not evidence of deletion. This internal check sees
-- real absence and can only repair the matching job, never another trip.
create or replace function private.reconcile_terminal_trip_deletion(p_job_id uuid,p_trip_id uuid)
returns boolean language plpgsql security definer set search_path=pg_catalog as $$
begin
  if exists(select from public.trips where id=p_trip_id) or exists(
    select from storage.objects where bucket_id='trip-assets' and
      (name like 'trips/'||p_trip_id::text||'/%' or name like 'shopping/'||p_trip_id::text||'/%'))
    then return false; end if;
  update private.trip_deletion_jobs set status='completed',lease_until=null,updated_at=clock_timestamp()
    where id=p_job_id and trip_id=p_trip_id and status='running';
  return found or exists(select from private.trip_deletion_jobs
    where id=p_job_id and trip_id=p_trip_id and status='completed');
end $$;
revoke all on function private.reconcile_terminal_trip_deletion(uuid,uuid) from public,anon,authenticated,service_role;

drop function public.claim_trip_deletion(uuid,text);
create function public.claim_trip_deletion(p_trip_id uuid,p_idempotency_key text)
returns table(job_id uuid,status text,claimed boolean,attempt integer)
language plpgsql security definer set search_path=pg_catalog, public as $$
declare actor uuid:=private.settlement_actor(); j private.trip_deletion_jobs;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if nullif(btrim(p_idempotency_key),'') is null then raise exception 'idempotency_key_required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_trip_id::text||':'||actor::text||':'||p_idempotency_key,0));
  select d.* into j from private.trip_deletion_jobs d where d.trip_id=p_trip_id
    and d.requested_by=actor and d.idempotency_key=p_idempotency_key for update;
  perform from public.trips t where t.id=p_trip_id for update;
  if not found then
    if j.id is not null and private.reconcile_terminal_trip_deletion(j.id,p_trip_id) then
      return query select j.id,'completed'::text,false,j.attempt;
      return;
    end if;
    raise exception 'trip_deletion_owner_required';
  end if;
  perform from public.trip_members m where m.trip_id=p_trip_id and m.user_id=actor
    and m.role='owner' and m.status='accepted' for update;
  if not found then raise exception 'trip_deletion_owner_required'; end if;
  if j.status='completed' then raise exception 'trip_deletion_terminal_conflict'; end if;
  if exists(select from private.trip_deletion_jobs d where d.trip_id=p_trip_id and d.status='running'
      and d.id is distinct from j.id and d.lease_until>clock_timestamp())
    then raise exception 'trip_deletion_busy'; end if;
  if j.id is null then
    insert into private.trip_deletion_jobs(trip_id,requested_by,idempotency_key)
      values(p_trip_id,actor,p_idempotency_key) returning * into j;
    if not found then raise exception 'job_not_saved'; end if;
  end if;
  if j.status='running' and j.lease_until>clock_timestamp() then
    return query select j.id,j.status,false,j.attempt;
    return;
  end if;
  update private.trip_deletion_jobs d set status='running',attempt=d.attempt+1,
    lease_until=clock_timestamp()+interval '3 minutes',updated_at=clock_timestamp()
    where d.id=j.id returning d.* into j;
  if not found then raise exception 'job_not_saved'; end if;
  return query select j.id,j.status,true,j.attempt;
end $$;
grant create on schema public to trip_claim_20261221;
alter function public.claim_trip_deletion(uuid,text) owner to trip_claim_20261221;
revoke create on schema public from trip_claim_20261221;
revoke all on function public.claim_trip_deletion(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.claim_trip_deletion(uuid,text) to authenticated;

-- Keep the legacy signatures for deployed callers but fail closed for
-- unfenced status writes. They cannot terminate a newer worker.
create or replace function public.write_trip_deletion_status(p_job_id uuid,p_status text)
returns boolean language sql security definer set search_path=pg_catalog, public as $$ select false $$;
create or replace function public.write_account_erasure_status(p_job_id uuid,p_status text)
returns boolean language sql security definer set search_path=pg_catalog, public as $$ select false $$;

create function public.account_erasure_step(p_job_id uuid,p_subject_id uuid,p_attempt integer,p_action text)
returns integer language plpgsql security definer set search_path=pg_catalog as $$
declare j private.account_erasure_jobs;
begin
  select * into j from private.account_erasure_jobs where id=p_job_id and subject_id=p_subject_id for update;
  if not found or p_attempt is null then return null; end if;
  if p_action='claim' and p_attempt=0 and (j.status in ('pending','failed') or
      (j.status='running' and j.lease_until<=clock_timestamp())) then
    update private.account_erasure_jobs set attempt=attempt+1,status='running',
      lease_until=clock_timestamp()+interval '3 minutes',updated_at=clock_timestamp()
      where id=j.id returning * into j;
  elsif p_action in ('failed','completed') and j.status='running' and j.attempt=p_attempt
    and j.lease_until>clock_timestamp() and
    ((p_action='failed')=exists(select from auth.users where id=p_subject_id)) then
    update private.account_erasure_jobs set status=p_action,lease_until=null,updated_at=clock_timestamp()
      where id=j.id returning * into j;
  else return null;
  end if;
  if not found then raise exception 'job_not_saved'; end if;
  return j.attempt;
end $$;

-- Both a standalone deletion and the server-only owned-trip cleanup
-- revalidate the same current owner under the transfer RPC's trip lock.
create function public.trip_deletion_step(p_job_id uuid,p_trip_id uuid,p_attempt integer,p_action text)
returns boolean language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; expiry timestamptz; account_job boolean:=p_action in ('owned_renew','owned_delete');
begin
  if p_attempt is null or p_attempt<1 or p_action is null or p_action not in
    ('renew','delete','failed','completed','owned_renew','owned_delete') then return false; end if;
  if account_job then
    select subject_id,lease_until into actor,expiry from private.account_erasure_jobs
      where id=p_job_id and status='running' and attempt=p_attempt for update;
  else
    select requested_by,lease_until into actor,expiry from private.trip_deletion_jobs
      where id=p_job_id and trip_id=p_trip_id and status='running' and attempt=p_attempt for update;
  end if;
  if actor is null or expiry is null or expiry<=clock_timestamp() then return false; end if;
  if p_action='completed' then return private.reconcile_terminal_trip_deletion(p_job_id,p_trip_id); end if;
  perform from public.trips where id=p_trip_id for update;
  if not found then return false; end if;
  perform from public.trip_members where trip_id=p_trip_id and user_id=actor
    and status='accepted' and role='owner' for update;
  if not found or expiry<=clock_timestamp() then return false; end if;
  if p_action in ('renew','failed') then
    update private.trip_deletion_jobs set updated_at=clock_timestamp(),
      status=case when p_action='failed' then 'failed' else 'running' end,
      lease_until=case when p_action='renew' then clock_timestamp()+interval '3 minutes' end
      where id=p_job_id and attempt=p_attempt and status='running';
    return found;
  end if;
  if p_action='owned_renew' then return true; end if;
  if exists(select from storage.objects where bucket_id='trip-assets' and
    (name like 'trips/'||p_trip_id::text||'/%' or name like 'shopping/'||p_trip_id::text||'/%'))
    then return false; end if;
  delete from public.trips where id=p_trip_id;
  if not found then return false; end if;
  if exists(select from public.trips where id=p_trip_id)
    or exists(select from public.expenses where trip_id=p_trip_id)
    or exists(select from public.trip_members where trip_id=p_trip_id)
    or exists(select from private.settlement_batches where trip_id=p_trip_id)
    then raise exception 'trip_deletion_incomplete'; end if;
  if account_job then delete from private.trip_deletion_jobs where trip_id=p_trip_id; end if;
  return true;
end $$;
revoke all on function public.account_erasure_step(uuid,uuid,integer,text),
  public.trip_deletion_step(uuid,uuid,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.account_erasure_step(uuid,uuid,integer,text),
  public.trip_deletion_step(uuid,uuid,integer,text) to service_role;

commit;
