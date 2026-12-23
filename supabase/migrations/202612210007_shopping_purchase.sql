begin;

create role shopping_writer_20261221 nologin noinherit nobypassrls;
grant shopping_writer_20261221 to postgres;
grant usage on schema public, private to shopping_writer_20261221;
grant execute on function private.settlement_actor(), public.is_trip_member(uuid),
  private.lock_settlement(uuid,uuid[]), private.settlement_version(uuid),
  private.settlement_command(uuid,text,uuid,jsonb,jsonb),
  public.save_private_expense(uuid,text,bigint,text,numeric,date,bigint,bigint,uuid,uuid,uuid,jsonb)
  to shopping_writer_20261221;
grant select(id,trip_id,name,currency,is_purchased,updated_at,actual_price),
  update(is_purchased,actual_price) on public.shopping_items to shopping_writer_20261221;
grant select(id,base_currency) on public.trips to shopping_writer_20261221;
grant select(trip_id,user_id,status) on public.trip_members to shopping_writer_20261221;
grant select(code,active,exponent) on public.currency_catalog to shopping_writer_20261221;
grant select on private.settlement_revisions,private.settlement_viewer_revisions to shopping_writer_20261221;
create policy shopping_trip on public.trips for select to shopping_writer_20261221
  using (public.is_trip_member(id));
create policy shopping_member on public.trip_members for select to shopping_writer_20261221
  using (user_id=private.settlement_actor() and status='accepted');
create policy shopping_catalog on public.currency_catalog for select to shopping_writer_20261221
  using (active and private.settlement_actor() is not null);

create table private.shopping_costs (
  buyer uuid references public.profiles on delete cascade,
  item_id uuid references public.shopping_items on delete cascade,
  expense_id uuid not null unique references public.expenses on delete cascade,
  primary key(buyer,item_id)
);
revoke all on private.shopping_costs from public,anon,authenticated,service_role;
alter table private.shopping_costs enable row level security;
grant select,insert on private.shopping_costs to shopping_writer_20261221;
create policy shopping_cost_owner on private.shopping_costs to shopping_writer_20261221
  using (buyer=private.settlement_actor()) with check (buyer=private.settlement_actor());

-- The shared row never carries a buyer, expense ID, registration flag or FX.
-- An ordinary PATCH may uncheck, but cannot forge a purchase, move its
-- identity to another trip, or rewind its optimistic concurrency token.
create function private.shopping_version() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
  if tg_op='INSERT' then
    if current_user='authenticated' and (new.is_purchased or new.actual_price is not null)
      then raise exception 'purchase_rpc_required'; end if;
    new.updated_at:=clock_timestamp();
  else
    if (new.id,new.trip_id,new.created_by) is distinct from (old.id,old.trip_id,old.created_by)
      then raise exception 'invalid_shopping_identity'; end if;
    if current_user<>'shopping_writer_20261221' and (
      (not old.is_purchased and new.is_purchased) or new.actual_price is distinct from old.actual_price
      or (old.is_purchased and new.currency<>old.currency))
      then raise exception 'purchase_rpc_required'; end if;
    if new.currency<>old.currency then new.actual_price:=null; end if;
    new.updated_at:=greatest(clock_timestamp(),old.updated_at+interval '1 microsecond');
  end if;
  return new;
end $$;
revoke all on function private.shopping_version() from public,anon,authenticated,service_role;
create trigger shopping_version before insert or update on public.shopping_items
  for each row execute function private.shopping_version();

create function public.complete_shopping_purchase(
  item_id uuid, expected_updated_at timestamptz, actual_minor text, currency text,
  add_private boolean, fx_to_base text, request_id uuid
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  actor uuid:=private.settlement_actor();
  headers jsonb:=nullif(current_setting('request.headers',true),'')::jsonb;
  tid uuid;
  member_role text;
  item record;
  v record;
  units bigint;
  price numeric;
  rate numeric;
  digits smallint;
  payload jsonb;
  result jsonb;
  cost uuid;
  created boolean:=false;
  stamp timestamptz;
begin
  -- Optional mobile preconditions can only restrict, never select the actor.
  if actor is null or headers->>'x-shopping-viewer'<>actor::text then
    raise exception 'not_authenticated';
  end if;
  if request_id is null or request_id='00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'invalid_command';
  end if;
  select s.trip_id into tid from public.shopping_items s where s.id=$1;
  if not found or headers->>'x-shopping-trip'<>tid::text then raise exception 'item_not_found'; end if;
  member_role:=private.lock_settlement(tid);
  if add_private is null or (add_private and member_role not in ('owner','editor')) then
    raise exception 'purchase_denied';
  end if;
  select s.name,s.currency,s.is_purchased,s.updated_at into item from public.shopping_items s
    where s.id=$1 and s.trip_id=tid for update;
  if not found then raise exception 'item_not_found'; end if;
  if expected_updated_at is null or not isfinite(expected_updated_at)
    or currency is null or currency !~ '^[A-Z]{3}$'
    or actual_minor !~ '^(0|[1-9][0-9]{0,18})$'
    or (add_private and (actual_minor is null or actual_minor='0' or fx_to_base is null))
    or (not add_private and fx_to_base is not null)
    or fx_to_base !~ '^[0-9]{1,18}([.][0-9]{1,12})?$'
  then raise exception 'invalid_purchase'; end if;
  units:=actual_minor::bigint;
  rate:=trim_scale(fx_to_base::numeric);
  if rate<=0 then raise exception 'invalid_rate'; end if;
  payload:=jsonb_build_array(item_id,extract(epoch from expected_updated_at),units,currency,
    add_private,rate,headers->>'x-shopping-base');
  result:=private.settlement_command(tid,'shopping_purchase',request_id,payload);
  if result is not null then return result; end if;
  if item.updated_at<>expected_updated_at or item.is_purchased or item.currency<>currency
    then raise exception 'stale'; end if;
  select c.exponent into digits from public.currency_catalog c where c.code=$4 and c.active;
  if digits is null or digits not between 0 and 4 then raise exception 'invalid_currency'; end if;
  price:=trim_scale(units::numeric/power(10::numeric,digits));
  if add_private then
    select * into v from private.settlement_version(tid);
    if headers->>'x-shopping-base'<>v.base_currency then raise exception 'stale'; end if;
    if v.exponent is null or (v.base_currency=currency and rate<>1)
      then raise exception 'invalid_rate'; end if;
  end if;
  update public.shopping_items s set is_purchased=true,actual_price=price
    where s.id=$1 and s.trip_id=tid and s.updated_at=$2 and not s.is_purchased
    returning s.updated_at into stamp;
  if not found or stamp<=expected_updated_at then raise exception 'purchase_not_saved'; end if;

  select c.expense_id into cost from private.shopping_costs c where c.buyer=actor and c.item_id=$1;
  if add_private and cost is null then
    -- Separate inner key: never alias an independent save_private_expense intent.
    result:=public.save_private_expense(tid,item.name,units,currency,rate,current_date,
      v.revision,v.viewer_revision,gen_random_uuid());
    cost:=(result->>'expense_id')::uuid;
    if cost is null or result->>'trip_id' is distinct from tid::text
      or result->'changed' is distinct from 'true'::jsonb then raise exception 'expense_not_saved'; end if;
    insert into private.shopping_costs values(actor,item_id,cost);
    if not found then raise exception 'link_not_saved'; end if;
    created:=true;
  end if;
  result:=jsonb_build_object('trip_id',tid,'item_id',item_id,'buyer',actor,'request_id',request_id,
    'updated_at',stamp,'is_purchased',true,'currency',currency,'actual_minor',actual_minor,
    'expense_id',cost,'created',created);
  return private.settlement_command(tid,'shopping_purchase',request_id,payload,result);
end $$;
grant create on schema public to shopping_writer_20261221;
alter function public.complete_shopping_purchase(uuid,timestamptz,text,text,boolean,text,uuid)
  owner to shopping_writer_20261221;
revoke create on schema public from shopping_writer_20261221;
revoke all on function public.complete_shopping_purchase(uuid,timestamptz,text,text,boolean,text,uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.complete_shopping_purchase(uuid,timestamptz,text,text,boolean,text,uuid)
  to authenticated;
commit;
