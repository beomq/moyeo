-- allow: SIZE_OK — one atomic migration installs invalidation before exposing reads.
begin;

create table private.settlement_revisions (
  trip_id uuid primary key references public.trips on delete cascade,
  revision bigint not null default 0 check (revision >= 0)
);
create table private.settlement_viewer_revisions (
  trip_id uuid references public.trips on delete cascade,
  user_id uuid references public.profiles on delete cascade,
  revision bigint not null default 0 check (revision >= 0),
  primary key (trip_id,user_id)
);
revoke all on private.settlement_revisions, private.settlement_viewer_revisions
  from public, anon, authenticated, service_role;

-- A missing row denotes version zero, including on upgrade. Do not recreate a
-- revision during a parent cascade. Concurrent writers increment under row lock.
create function private.bump_settlement_revision(p_trip_id uuid, p_user_id uuid default null)
returns void language plpgsql security definer set search_path = pg_catalog as $$
begin
  if not exists (select from public.trips where id=p_trip_id) then return; end if;
  if p_user_id is null then
    insert into private.settlement_revisions as r values (p_trip_id,1)
    on conflict (trip_id) do update set revision=r.revision+1;
  elsif exists (select from public.profiles where id=p_user_id) then
    insert into private.settlement_viewer_revisions as r values (p_trip_id,p_user_id,1)
    on conflict (trip_id,user_id) do update set revision=r.revision+1;
  end if;
end $$;

create function private.invalidate_settlement_read()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
declare
  source_ids uuid[];
  parent record;
begin
  case tg_table_name
    when 'trips' then perform private.bump_settlement_revision(new.id);
    when 'trip_members','expense_currency_drafts' then
      if tg_op='UPDATE' and old.trip_id<>new.trip_id then
        perform private.bump_settlement_revision(old.trip_id);
      end if;
      perform private.bump_settlement_revision(coalesce(new.trip_id,old.trip_id));
    when 'expenses' then
      if tg_op='DELETE' or (tg_op='UPDATE' and old.visibility<>new.visibility) then
        perform private.bump_settlement_revision(old.trip_id,case when old.visibility='private' then old.created_by end);
      end if;
      if tg_op<>'DELETE' then
        perform private.bump_settlement_revision(new.trip_id,case when new.visibility='private' then new.created_by end);
      end if;
    when 'expense_participant_minor' then
      select array_agg(p.expense_id) into source_ids from public.expense_participants p
      where p.id in (old.expense_participant_id,new.expense_participant_id);
    when 'expense_participants','expense_currency_ledger' then
      source_ids := array[old.expense_id,new.expense_id];
  end case;
  -- If the parent already disappeared, its own trigger covers the deletion.
  if source_ids is not null then
    for parent in select trip_id,visibility,created_by from public.expenses
      where id=any(source_ids) order by trip_id,id
    loop
      perform private.bump_settlement_revision(parent.trip_id,
        case when parent.visibility='private' then parent.created_by end);
    end loop;
  end if;
  return null;
end $$;
revoke all on function private.bump_settlement_revision(uuid,uuid),private.invalidate_settlement_read()
  from public, anon, authenticated, service_role;
create trigger settlement_expense after insert or update or delete on public.expenses
  for each row execute function private.invalidate_settlement_read();
create trigger settlement_share after insert or update or delete on public.expense_participants
  for each row execute function private.invalidate_settlement_read();
create trigger settlement_minor after insert or update or delete on public.expense_participant_minor
  for each row execute function private.invalidate_settlement_read();
create trigger settlement_ledger after insert or update or delete on public.expense_currency_ledger
  for each row execute function private.invalidate_settlement_read();
create trigger settlement_draft after insert or update or delete on public.expense_currency_drafts
  for each row execute function private.invalidate_settlement_read();
create trigger settlement_member after insert or update or delete on public.trip_members
  for each row execute function private.invalidate_settlement_read();
create trigger settlement_base after update of base_currency on public.trips
  for each row when (old.base_currency is distinct from new.base_currency)
  execute function private.invalidate_settlement_read();

-- No client inherits this role. Even inside the RPCs, RLS filters expenses
-- and their children. The only readable draft column is the trip identifier.
create role settlement_reader_20261221 nologin noinherit nobypassrls;
grant settlement_reader_20261221 to postgres;
grant usage on schema public,private to settlement_reader_20261221;
-- The auth schema is managed separately. Expose only the calling identity,
-- without granting the reader access to auth tables or the schema itself.
create function private.settlement_actor() returns uuid
language sql stable security definer set search_path = pg_catalog as $$ select auth.uid() $$;
revoke all on function private.settlement_actor() from public,anon,authenticated,service_role;
grant execute on function private.settlement_actor(),public.is_trip_member(uuid),private.try_json_object(text)
  to settlement_reader_20261221;
grant select on private.settlement_revisions,private.settlement_viewer_revisions,
  public.expenses,public.expense_participants,public.expense_participant_minor,
  public.expense_currency_ledger to settlement_reader_20261221;
grant select (trip_id) on public.expense_currency_drafts to settlement_reader_20261221;
grant select (trip_id,user_id,status) on public.trip_members to settlement_reader_20261221;
grant select (id,base_currency) on public.trips to settlement_reader_20261221;
grant select (code,exponent,active) on public.currency_catalog to settlement_reader_20261221;
create policy settlement_trip_read on public.trips for select to settlement_reader_20261221
  using (public.is_trip_member(id));
create policy settlement_currency_read on public.currency_catalog for select to settlement_reader_20261221
  using (private.settlement_actor() is not null);
create policy settlement_draft_presence on public.expense_currency_drafts for select to settlement_reader_20261221
  using (public.is_trip_member(trip_id));
create policy settlement_visible on public.expenses for select to settlement_reader_20261221
  using (trip_id in (select m.trip_id from public.trip_members m
    where m.user_id=(select private.settlement_actor()) and m.status='accepted')
    and (visibility='trip' or created_by=(select private.settlement_actor())));
create policy settlement_participants on public.expense_participants for select to settlement_reader_20261221
  using (expense_id in (select id from public.expenses));
create policy settlement_ledger on public.expense_currency_ledger for select to settlement_reader_20261221
  using (expense_id in (select id from public.expenses));
create policy settlement_minor on public.expense_participant_minor for select to settlement_reader_20261221
  using (expense_participant_id in (select id from public.expense_participants));

create function private.settlement_version(p_trip_id uuid)
returns table(revision bigint,viewer_revision bigint,base_currency text,exponent smallint)
language plpgsql stable security invoker set search_path = pg_catalog as $$
begin
  if private.settlement_actor() is null then raise exception 'not_authenticated'; end if;
  return query
    select coalesce(r.revision,0),coalesce(v.revision,0),t.base_currency,c.exponent::smallint
    from public.trips t
    join public.trip_members m on m.trip_id=t.id and m.user_id=private.settlement_actor() and m.status='accepted'
    left join public.currency_catalog c on c.code=t.base_currency and c.active
    left join private.settlement_revisions r on r.trip_id=t.id
    left join private.settlement_viewer_revisions v on v.trip_id=t.id and v.user_id=private.settlement_actor()
    where t.id=p_trip_id;
  if not found then raise exception 'trip_not_found'; end if;
end $$;

-- One row per share, including a sentinel for an expense with no participants.
-- Restrict IDs before joining children for page/detail. Keep departed parties
-- in the arithmetic; only an unresolved external share requires membership.
create function private.settlement_scope(p_trip_id uuid,p_ids uuid[] default null)
returns table (
  expense public.expenses, ledger public.expense_currency_ledger,
  participant public.expense_participants, amount_minor bigint,
  first_share boolean, shared boolean, outstanding boolean,
  reasons text[], settlement_kind text, can_confirm_direct_receipt boolean
) language sql stable security invoker set search_path = pg_catalog as $$
  with members as materialized (
    select user_id from public.trip_members where trip_id=p_trip_id and status='accepted'
  ), visible as materialized (
    select e as expense, case when left(e.memo,1)='{' and right(e.memo,1)='}'
      then private.try_json_object(e.memo) end as memo
    from public.expenses e where e.trip_id=p_trip_id and (p_ids is null or e.id=any(p_ids))
      and (e.visibility='trip' or e.created_by=(select private.settlement_actor()))
      and private.settlement_actor() in (select user_id from members)
  ), shares as (
    select v.expense,l as ledger,p as participant,m.amount_minor,
      (v.expense).visibility='trip' and (v.expense).usage_type='shared'
        and (v.memo->'isDeposit') is distinct from 'true'::jsonb
        and case
          when v.memo->>'paymentType' in ('personal','shared') then true
          when v.memo->>'paymentType' in ('common','private') or v.memo->>'payerType'='shared' then false
          when v.memo->>'usageType' in ('individual','private','common') then false
          else true end as shared,
      m.amount_minor>0 and p.user_id<>(v.expense).paid_by as external_share,
      payer.user_id is null or debtor.user_id is null as absent,
      l.base_currency<>t.base_currency or l.original_currency<>(v.expense).currency
        or c.code is null as currency_error
    from visible v join public.trips t on t.id=(v.expense).trip_id
    left join public.expense_currency_ledger l on l.expense_id=(v.expense).id
    left join public.currency_catalog c on c.code=l.original_currency and c.active
    left join public.expense_participants p on p.expense_id=(v.expense).id
    left join public.expense_participant_minor m on m.expense_participant_id=p.id
    left join members payer on payer.user_id=(v.expense).paid_by
    left join members debtor on debtor.user_id=p.user_id
  ), facts as (
    select s.*, row_number() over w=1 as first_share,
      count(amount_minor) over w <> count(*) over w as missing,
      sum(amount_minor) over w as total,
      count(*) filter (where external_share) over w as required,
      count(*) filter (where external_share and not (participant).is_settled) over w as pending,
      bool_or(absent and external_share and not (participant).is_settled) over w as departed,
      bool_or(external_share and (participant).is_settled<>((participant).settled_at is not null)) over w as conflict
    from shares s window w as (partition by (expense).id)
  ), checked as (
    select f.*,case when (expense).visibility='private' then '{}'::text[] else array_remove(array[
      case when (ledger).expense_id is null or (ledger).fx_kind='legacy_unknown' then 'legacy' end,
      case when (ledger).expense_id is not null and missing then 'missing_minor' end,
      case when not missing and total<>(ledger).base_amount_minor then 'sum_mismatch' end,
      case when (ledger).expense_id is not null and currency_error then 'currency_mismatch' end,
      case when shared and departed then 'departed' end,
      case when shared and (conflict or (expense).settlement_status not in ('settled','unsplit','unsettled')
        or ((expense).settlement_status='settled')<>(required>0 and pending=0))
        then 'ambiguous_status' end
    ],null) end as reasons
    from facts f
  )
  select expense,ledger,participant,amount_minor,first_share,shared,
    coalesce(shared and external_share and not (participant).is_settled,false),
    reasons, case
      when not shared then 'not_required'
      when cardinality(reasons)>0 then 'review'
      when required=0 then 'not_required'
      when pending=0 then 'direct'
      else 'open' end,
    shared and required>0 and cardinality(reasons)=0 and (expense).paid_by=(select private.settlement_actor())
  from checked
$$;

create function public.trip_settlement_snapshot(p_trip_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare v record;
begin
  select * into v from private.settlement_version(p_trip_id);
  return (
    with scope as materialized (select * from private.settlement_scope(p_trip_id)),
    totals as (
      select count(*) as visible_count,count(*) filter (where (expense).visibility='trip') as public_count,
        count((ledger).expense_id) filter (where (expense).visibility='trip') as ledger_count,
        coalesce(sum((ledger).base_amount_minor) filter (where (expense).visibility='trip'),0) as confirmed,
        coalesce(sum((ledger).base_amount_minor) filter (where shared),0) as shared_total
      from scope where first_share
    ), issues as (
      select unnest(reasons) as reason from scope where first_share
      union select 'draft' where exists (select from public.expense_currency_drafts where trip_id=p_trip_id)
      union select 'currency_mismatch' where v.exponent is null
    ), contributions as (
      select party.* from scope s cross join lateral (values
        ((s.expense).paid_by, s.amount_minor, 0::bigint, case when s.outstanding then s.amount_minor else 0 end),
        ((s.participant).user_id, 0::bigint, s.amount_minor, case when s.outstanding then -s.amount_minor else 0 end)
      ) party(user_id,paid,owed,net)
      where shared and not (reasons && array['legacy','missing_minor','sum_mismatch','currency_mismatch'])
    ), balances as (
      select user_id,sum(paid)::bigint::text as paid_minor,sum(owed)::bigint::text as owed_minor,
        sum(net)::bigint::text as net_minor from contributions group by user_id
    )
    select jsonb_build_object(
      'revision',v.revision::text,'viewer_revision',v.viewer_revision::text,
      'base_currency',v.base_currency,'exponent',v.exponent,
      'public_count',public_count,'visible_count',visible_count,'ledger_count',ledger_count,
      'confirmed_total_minor',confirmed::bigint::text,'shared_total_minor',shared_total::bigint::text,
      'complete',not exists (select from issues),'reasons',array(select reason from issues order by reason),
      'balances',coalesce((select jsonb_agg(b order by b.user_id) from balances b),'[]'::jsonb),
      'active_batch',null
    ) from totals
  );
end $$;

create function private.settlement_rows(p_trip_id uuid,p_ids uuid[])
returns table(expense_date date,id uuid,payload jsonb)
language sql stable security invoker set search_path = pg_catalog as $$
  with scope as materialized (select * from private.settlement_scope(p_trip_id,p_ids)),
  children as (
    select (expense).id as expense_id,
      jsonb_agg(participant order by (participant).user_id)
        filter (where (participant).id is not null) as participants,
      jsonb_agg(jsonb_build_object('user_id',(participant).user_id,'amount_minor',amount_minor::text,
        'is_settled',(participant).is_settled,'settled_at',(participant).settled_at)
        order by (participant).user_id) filter (where amount_minor is not null) as shares
    from scope group by (expense).id
  )
  select (expense).expense_date,(expense).id,to_jsonb(expense) || jsonb_build_object(
    'expense_participants',coalesce(c.participants,'[]'::jsonb),
    'ledger',case when (ledger).expense_id is not null then to_jsonb(ledger) || jsonb_build_object(
      'fx_to_base',(ledger).fx_to_base::text,
      'original_amount_minor',(ledger).original_amount_minor::text,
      'base_amount_minor',(ledger).base_amount_minor::text) end,
    'shares',coalesce(c.shares,'[]'::jsonb),'settlement_kind',settlement_kind,
    'can_confirm_direct_receipt',can_confirm_direct_receipt,'reasons',reasons)
  from scope join children c on c.expense_id=(expense).id where first_share
$$;

create function public.trip_expense_page(
  p_trip_id uuid,p_revision bigint,p_viewer_revision bigint,
  p_after_date date default null,p_after_id uuid default null,p_limit integer default 100
) returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare
  v record;
  page_size integer := least(p_limit,100);
  ids uuid[];
  result jsonb;
  last_row jsonb;
begin
  select * into v from private.settlement_version(p_trip_id);
  if (v.revision,v.viewer_revision) is distinct from (p_revision,p_viewer_revision) then
    raise exception 'stale';
  end if;
  if (p_after_date is null)<>(p_after_id is null) then raise exception 'invalid_cursor'; end if;
  if page_size<1 then raise exception 'invalid_limit'; end if;
  ids := array(select e.id from public.expenses e where e.trip_id=p_trip_id
    and (e.visibility='trip' or e.created_by=(select private.settlement_actor()))
    and (p_after_date is null or (e.expense_date,e.id)>(p_after_date,p_after_id))
    order by e.expense_date,e.id limit page_size+1);
  select coalesce(jsonb_agg(payload order by expense_date,id),'[]'::jsonb) into result
    from private.settlement_rows(p_trip_id,ids[1:page_size]);
  if jsonb_array_length(result)<>least(cardinality(ids),page_size) then raise exception 'stale'; end if;
  last_row := result->-1;
  return jsonb_build_object('rows',result,'revision',v.revision::text,'viewer_revision',v.viewer_revision::text,
    'next',case when cardinality(ids)>page_size then jsonb_build_object(
      'expense_date',last_row->'expense_date','id',last_row->'id') end);
end $$;

create function public.trip_expense_detail(p_trip_id uuid,p_expense_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare result jsonb;
begin
  perform private.settlement_version(p_trip_id);
  select payload into result from private.settlement_rows(p_trip_id,array[p_expense_id]);
  if not found then raise exception 'expense_not_found'; end if;
  return result;
end $$;

revoke all on function private.settlement_version(uuid),private.settlement_scope(uuid,uuid[]),
  private.settlement_rows(uuid,uuid[]) from public,anon,authenticated,service_role;
grant execute on function private.settlement_version(uuid),private.settlement_scope(uuid,uuid[]),
  private.settlement_rows(uuid,uuid[]) to settlement_reader_20261221;
grant create on schema public to settlement_reader_20261221;
alter function public.trip_settlement_snapshot(uuid) owner to settlement_reader_20261221;
alter function public.trip_expense_page(uuid,bigint,bigint,date,uuid,integer) owner to settlement_reader_20261221;
alter function public.trip_expense_detail(uuid,uuid) owner to settlement_reader_20261221;
revoke create on schema public from settlement_reader_20261221;
revoke all on function public.trip_settlement_snapshot(uuid),
  public.trip_expense_page(uuid,bigint,bigint,date,uuid,integer),public.trip_expense_detail(uuid,uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.trip_settlement_snapshot(uuid),
  public.trip_expense_page(uuid,bigint,bigint,date,uuid,integer),public.trip_expense_detail(uuid,uuid)
  to authenticated;

commit;
