begin;

create role profile_reader_20261221 nologin noinherit nobypassrls;
grant profile_reader_20261221 to postgres;
grant usage on schema public, private to profile_reader_20261221;
grant execute on function private.settlement_actor(), private.try_json_object(text),
  public.is_trip_member(uuid) to profile_reader_20261221;
grant select (id,title,description,base_currency) on public.trips to profile_reader_20261221;
grant select (trip_id,user_id,status) on public.trip_members to profile_reader_20261221;
grant select (id,name,avatar_url) on public.profiles to profile_reader_20261221;
grant select (code,exponent) on public.currency_catalog to profile_reader_20261221;
grant select (id,trip_id,title,visibility,created_by,paid_by,amount_base,memo,usage_type)
  on public.expenses to profile_reader_20261221;
grant select (expense_id,base_amount_minor,base_currency)
  on public.expense_currency_ledger to profile_reader_20261221;
grant select (id,expense_id,user_id,amount) on public.expense_participants to profile_reader_20261221;
grant select (expense_participant_id,amount_minor)
  on public.expense_participant_minor to profile_reader_20261221;

-- members_read_trip already scopes membership rows to trips the caller joined.
create policy profile_accepted_members on public.trip_members as restrictive
  for select to profile_reader_20261221 using (status='accepted' and public.is_trip_member(trip_id));
create policy profile_trips on public.trips for select to profile_reader_20261221
  using (public.is_trip_member(id));
create policy profile_displays on public.profiles for select to profile_reader_20261221
  using (id in (select user_id from public.trip_members where status='accepted'));
create policy profile_currency on public.currency_catalog for select to profile_reader_20261221
  using ((select private.settlement_actor()) is not null);
create policy profile_visible on public.expenses for select to profile_reader_20261221
  using (trip_id in (select trip_id from public.trip_members
    where user_id=(select private.settlement_actor()) and status='accepted')
    and (visibility='trip' or (created_by=(select private.settlement_actor())
      and paid_by=(select private.settlement_actor()))));
create policy profile_ledger on public.expense_currency_ledger for select to profile_reader_20261221
  using (expense_id in (select id from public.expenses));
create policy profile_own_share on public.expense_participants for select to profile_reader_20261221
  using (user_id=(select private.settlement_actor()) and expense_id in (select id from public.expenses));
create policy profile_share_minor on public.expense_participant_minor for select to profile_reader_20261221
  using (expense_participant_id in (select id from public.expense_participants));

create function public.my_travel_stats_page(p_after_trip_id uuid default null, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare
  actor uuid := private.settlement_actor();
  ids uuid[];
  result jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_limit is null or p_limit not between 1 and 50 then raise exception 'invalid_limit'; end if;
  if p_after_trip_id is not null and not exists (
    select from public.trip_members where user_id=actor and trip_id=p_after_trip_id and status='accepted'
  ) then raise exception 'invalid_cursor'; end if;
  ids := array(select trip_id from public.trip_members
    where user_id=actor and status='accepted' and (p_after_trip_id is null or trip_id>p_after_trip_id)
    order by trip_id limit p_limit+1);

  with page as materialized (
    select t.id,t.title,t.base_currency,c.exponent,private.try_json_object(t.description)->'city' as city
    from public.trips t join public.currency_catalog c on c.code=t.base_currency
    where t.id=any(ids[1:p_limit])
  ), visible as materialized (
    select e.id,e.trip_id,e.title,e.paid_by,e.visibility,e.usage_type,e.amount_base,
      case when left(e.memo,1)='{' and right(e.memo,1)='}' then private.try_json_object(e.memo) end as memo
    from public.expenses e join page t on t.id=e.trip_id
    where e.visibility='trip' or (e.created_by=actor and e.paid_by=actor)
  ), classified as (
    select e.*,case
      when memo->>'paymentType' in ('personal','shared','common','private') then memo->>'paymentType'
      when memo->>'payerType'='shared' then 'common'
      when memo->>'usageType' in ('individual','private','common','shared','personal') then memo->>'usageType'
      else usage_type end as kind
    from visible e where (memo->'isDeposit') is distinct from 'true'::jsonb
  ), burdens as (
    select e.trip_id,e.title,t.exponent,
      case when l.base_currency<>t.base_currency then null
        when e.visibility='private' or e.kind in ('individual','private') then
          case when e.paid_by=actor then coalesce(l.base_amount_minor,e.amount_base*power(10::numeric,t.exponent)) else 0 end
        when p.id is null then 0
        when l.expense_id is not null then s.amount_minor
        else p.amount*power(10::numeric,t.exponent) end as amount
    from classified e join page t on t.id=e.trip_id
    left join public.expense_currency_ledger l on l.expense_id=e.id
    left join public.expense_participants p on p.expense_id=e.id and p.user_id=actor
    left join public.expense_participant_minor s on s.expense_participant_id=p.id
    where e.kind is distinct from 'common'
  ), totals as (
    -- Never round pre-ledger fractions to an invented minor unit. Report them
    -- separately for display only; a missing v2 share is not a legacy row.
    select trip_id,title,
      case when bool_and(amount is not null and amount>=0) then
        coalesce(sum(amount) filter(where amount=trunc(amount)),0)::bigint::text end as amount_minor,
      sum(amount/power(10::numeric,exponent)) filter(where amount<>trunc(amount))::text as legacy_amount
    from burdens where amount is distinct from 0 group by trip_id,title
  ), spending as (
    select trip_id,jsonb_agg(jsonb_build_object('title',title,'amount_minor',amount_minor,
      'legacy_amount',legacy_amount) order by title) as items from totals group by trip_id
  ), people as (
    select m.trip_id,jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'avatar_url',p.avatar_url)
      order by p.id) as items
    from page t join public.trip_members m on m.trip_id=t.id
    join public.profiles p on p.id=m.user_id
    where m.user_id<>actor and m.status='accepted' group by m.trip_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',t.id,'title',t.title,'base_currency',t.base_currency,'exponent',t.exponent,
    'city',case when jsonb_typeof(t.city)='string' then t.city end,
    'spending',coalesce(s.items,'[]'::jsonb),'companions',coalesce(p.items,'[]'::jsonb)
  ) order by t.id),'[]'::jsonb) into result
  from page t left join spending s on s.trip_id=t.id left join people p on p.trip_id=t.id;
  if jsonb_array_length(result)<>least(cardinality(ids),p_limit) then raise exception 'incomplete_page'; end if;
  return jsonb_build_object('viewer_id',actor,'rows',result,
    'next',case when cardinality(ids)>p_limit then ids[p_limit] end);
end $$;

grant create on schema public to profile_reader_20261221;
alter function public.my_travel_stats_page(uuid,integer) owner to profile_reader_20261221;
revoke create on schema public from profile_reader_20261221;
revoke all on function public.my_travel_stats_page(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.my_travel_stats_page(uuid,integer) to authenticated;
commit;
