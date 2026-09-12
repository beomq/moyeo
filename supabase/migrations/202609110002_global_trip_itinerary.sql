begin;

create table public.trip_stops (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  destination_id uuid not null references public.destination_identities(id),
  position integer not null check (position >= 0),
  local_start_date date,
  local_end_date date,
  timezone text,
  visit_kind text not null default 'visit' check (visit_kind in ('visit', 'transit')),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint trip_stops_date_shape check (
    (local_start_date is null and local_end_date is null)
    or (
      local_start_date is not null
      and local_end_date is not null
      and timezone is not null
      and local_end_date >= local_start_date
    )
  ),
  constraint trip_stops_trip_position_unique
    unique (trip_id, position) deferrable initially immediate
);

create index trip_stops_trip_destination_idx
  on public.trip_stops(trip_id, destination_id);

alter table public.places
  add column destination_id uuid references public.destination_identities(id) on delete set null,
  add column provider text,
  add column provider_place_id text;

alter table public.schedules
  alter column start_at drop not null,
  add column stop_id uuid references public.trip_stops(id) on delete set null,
  add column departure_stop_id uuid references public.trip_stops(id) on delete set null,
  add column arrival_stop_id uuid references public.trip_stops(id) on delete set null,
  add column local_start_date date,
  add column local_start_time time,
  add column timezone text,
  add column local_end_date date,
  add column local_end_time time,
  add column end_timezone text;

create index schedules_stop_idx on public.schedules(stop_id) where stop_id is not null;
create index schedules_departure_stop_idx on public.schedules(departure_stop_id) where departure_stop_id is not null;
create index schedules_arrival_stop_idx on public.schedules(arrival_stop_id) where arrival_stop_id is not null;

create function private.itinerary_timezone_is_valid(p_timezone text)
returns boolean
language sql
stable
set search_path = pg_catalog
as $$
  select p_timezone is not null
    and exists (
      select 1
      from pg_catalog.pg_timezone_names zone
      where zone.name = p_timezone
    )
$$;

create function private.guard_trip_stop_contract()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
begin
  if tg_op = 'UPDATE' and new.trip_id is distinct from old.trip_id then
    raise exception 'trip_stop_trip_immutable';
  end if;

  if new.timezone is not null
    and not private.itinerary_timezone_is_valid(new.timezone) then
    raise exception 'unknown_timezone';
  end if;

  return null;
end;
$$;

create constraint trigger trip_stop_contract_guard
  after insert or update on public.trip_stops
  deferrable initially immediate
  for each row execute function private.guard_trip_stop_contract();

create function private.guard_schedule_context_contract()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
declare
  referenced_stop public.trip_stops%rowtype;
begin
  if new.stop_id is not null then
    if new.departure_stop_id is not null or new.arrival_stop_id is not null then
      raise exception 'schedule_stop_shape_invalid';
    end if;
  elsif (new.departure_stop_id is null) <> (new.arrival_stop_id is null) then
    raise exception 'schedule_movement_shape_invalid';
  elsif new.departure_stop_id is not null
    and new.departure_stop_id = new.arrival_stop_id then
    raise exception 'schedule_movement_stops_must_differ';
  end if;

  if new.stop_id is not null then
    select * into referenced_stop
    from public.trip_stops stop
    where stop.id = new.stop_id;
    if not found or referenced_stop.trip_id <> new.trip_id then
      raise exception 'schedule_stop_trip_mismatch';
    end if;
  end if;

  if new.departure_stop_id is not null then
    select * into referenced_stop
    from public.trip_stops stop
    where stop.id = new.departure_stop_id;
    if not found or referenced_stop.trip_id <> new.trip_id then
      raise exception 'schedule_departure_stop_trip_mismatch';
    end if;

    select * into referenced_stop
    from public.trip_stops stop
    where stop.id = new.arrival_stop_id;
    if not found or referenced_stop.trip_id <> new.trip_id then
      raise exception 'schedule_arrival_stop_trip_mismatch';
    end if;
  end if;

  if new.place_id is not null and not exists (
    select 1 from public.places place
    where place.id = new.place_id and place.trip_id = new.trip_id
  ) then
    raise exception 'schedule_place_trip_mismatch';
  end if;

  if new.local_start_date is null then
    if new.local_start_time is not null or new.timezone is not null then
      raise exception 'schedule_start_shape_invalid';
    end if;
    if (new.stop_id is not null or new.departure_stop_id is not null)
      and new.start_at is not null then
      raise exception 'schedule_start_shape_invalid';
    end if;
  else
    if not private.itinerary_timezone_is_valid(new.timezone) then
      raise exception 'unknown_timezone';
    end if;
    if new.local_start_time is null then
      if new.start_at is not null then
        raise exception 'schedule_start_shape_invalid';
      end if;
    elsif new.start_at is null
      or (new.start_at at time zone new.timezone)::date <> new.local_start_date
      or (new.start_at at time zone new.timezone)::time <> new.local_start_time then
      raise exception 'schedule_start_instant_mismatch';
    end if;
  end if;

  if new.local_end_date is null then
    if new.local_end_time is not null or new.end_timezone is not null then
      raise exception 'schedule_end_shape_invalid';
    end if;
    if (new.stop_id is not null or new.departure_stop_id is not null)
      and new.end_at is not null then
      raise exception 'schedule_end_shape_invalid';
    end if;
  else
    if new.local_start_date is null then
      raise exception 'schedule_start_required';
    end if;
    if not private.itinerary_timezone_is_valid(new.end_timezone) then
      raise exception 'unknown_end_timezone';
    end if;
    if new.local_end_time is null then
      if new.end_at is not null then
        raise exception 'schedule_end_shape_invalid';
      end if;
    elsif new.end_at is null
      or (new.end_at at time zone new.end_timezone)::date <> new.local_end_date
      or (new.end_at at time zone new.end_timezone)::time <> new.local_end_time then
      raise exception 'schedule_end_instant_mismatch';
    end if;
  end if;

  if new.start_at is not null and new.end_at is not null and new.end_at < new.start_at then
    raise exception 'schedule_arrival_before_departure';
  end if;

  return null;
end;
$$;

create constraint trigger schedule_context_contract_guard
  after insert or update on public.schedules
  deferrable initially immediate
  for each row execute function private.guard_schedule_context_contract();

alter table public.trip_stops enable row level security;

create policy trip_stops_read_members
  on public.trip_stops for select to authenticated
  using (public.is_trip_member(trip_id));
create policy trip_stops_insert_editors
  on public.trip_stops for insert to authenticated
  with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy trip_stops_update_editors
  on public.trip_stops for update to authenticated
  using (public.trip_role(trip_id) in ('owner', 'editor'))
  with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy trip_stops_delete_editors
  on public.trip_stops for delete to authenticated
  using (public.trip_role(trip_id) in ('owner', 'editor'));

create policy destination_identities_itinerary_read
  on public.destination_identities for select to authenticated
  using (
    confirmed_by = auth.uid()
    or exists (
      select 1
      from public.trip_stops stop
      where stop.destination_id = destination_identities.id
        and public.is_trip_member(stop.trip_id)
    )
  );

revoke all on public.trip_stops from public, anon, authenticated;
grant select, insert, update, delete on public.trip_stops to authenticated;
grant select on public.destination_identities to authenticated;
grant all on public.trip_stops to service_role;

create function public.upsert_trip_stop(
  p_stop_id uuid,
  p_trip_id uuid,
  p_destination_id uuid,
  p_position integer,
  p_local_start_date date,
  p_local_end_date date,
  p_timezone text,
  p_visit_kind text
) returns public.trip_stops
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  actor_role public.trip_role;
  existing_stop public.trip_stops%rowtype;
  result public.trip_stops%rowtype;
begin
  if actor is null then
    raise exception 'not_authenticated';
  end if;

  perform 1 from public.trips trip where trip.id = p_trip_id for key share;
  if not found then
    raise exception 'trip_not_found';
  end if;

  select member.role into actor_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status;
  if actor_role is null or actor_role not in ('owner'::public.trip_role, 'editor'::public.trip_role) then
    raise exception 'trip_itinerary_write_forbidden';
  end if;

  if p_stop_id is not null then
    select * into existing_stop
    from public.trip_stops stop
    where stop.id = p_stop_id
    for update;
    if not found then
      raise exception 'trip_stop_not_found';
    end if;
    if existing_stop.trip_id <> p_trip_id then
      raise exception 'trip_stop_trip_mismatch';
    end if;
  end if;

  select member.role into actor_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
  for update;
  if actor_role is null or actor_role not in ('owner'::public.trip_role, 'editor'::public.trip_role) then
    raise exception 'trip_itinerary_write_forbidden';
  end if;

  if p_destination_id is null or not exists (
    select 1 from public.destination_identities identity
    where identity.id = p_destination_id
  ) then
    raise exception 'destination_not_found';
  end if;

  if p_stop_id is null then
    insert into public.trip_stops (
      trip_id, destination_id, position, local_start_date, local_end_date,
      timezone, visit_kind, created_by
    ) values (
      p_trip_id, p_destination_id, p_position, p_local_start_date,
      p_local_end_date, p_timezone, p_visit_kind, actor
    ) returning * into result;
  else
    update public.trip_stops stop
    set destination_id = p_destination_id,
        position = p_position,
        local_start_date = p_local_start_date,
        local_end_date = p_local_end_date,
        timezone = p_timezone,
        visit_kind = p_visit_kind,
        updated_at = now()
    where stop.id = p_stop_id
    returning * into result;
  end if;

  return result;
end;
$$;

create function public.reorder_trip_stops(
  p_trip_id uuid,
  p_ordered_stop_ids uuid[]
) returns setof public.trip_stops
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  actor_role public.trip_role;
  current_count integer;
  requested_count integer;
  distinct_requested_count integer;
begin
  if actor is null then
    raise exception 'not_authenticated';
  end if;
  if p_ordered_stop_ids is null then
    raise exception 'trip_stop_order_invalid';
  end if;

  perform 1 from public.trips trip where trip.id = p_trip_id for key share;
  if not found then
    raise exception 'trip_not_found';
  end if;

  select member.role into actor_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status;
  if actor_role is null or actor_role not in ('owner'::public.trip_role, 'editor'::public.trip_role) then
    raise exception 'trip_itinerary_write_forbidden';
  end if;

  perform stop.id
  from public.trip_stops stop
  where stop.trip_id = p_trip_id
  order by stop.id
  for update;

  select member.role into actor_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
  for update;
  if actor_role is null or actor_role not in ('owner'::public.trip_role, 'editor'::public.trip_role) then
    raise exception 'trip_itinerary_write_forbidden';
  end if;

  select count(*) into current_count
  from public.trip_stops stop
  where stop.trip_id = p_trip_id;
  select count(*), count(distinct requested.id)
  into requested_count, distinct_requested_count
  from unnest(p_ordered_stop_ids) requested(id);

  if requested_count <> current_count
    or distinct_requested_count <> requested_count
    or exists (select 1 from unnest(p_ordered_stop_ids) requested(id) where requested.id is null)
    or exists (
      select 1 from unnest(p_ordered_stop_ids) requested(id)
      left join public.trip_stops stop
        on stop.id = requested.id and stop.trip_id = p_trip_id
      where stop.id is null
    ) then
    raise exception 'trip_stop_order_set_mismatch';
  end if;

  set constraints trip_stops_trip_position_unique deferred;
  update public.trip_stops stop
  set position = requested.ordinality - 1,
      updated_at = now()
  from unnest(p_ordered_stop_ids) with ordinality requested(id, ordinality)
  where stop.id = requested.id;
  set constraints trip_stops_trip_position_unique immediate;

  return query
  select stop.*
  from public.trip_stops stop
  where stop.trip_id = p_trip_id
  order by stop.position, stop.id;
end;
$$;

create function public.upsert_schedule_context(
  p_schedule_id uuid,
  p_trip_id uuid,
  p_stop_id uuid,
  p_departure_stop_id uuid,
  p_arrival_stop_id uuid,
  p_local_start_date date,
  p_local_start_time time,
  p_timezone text,
  p_start_at timestamptz,
  p_local_end_date date,
  p_local_end_time time,
  p_end_timezone text,
  p_end_at timestamptz,
  p_status text
) returns public.schedules
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  actor_role public.trip_role;
  locked_stop public.trip_stops%rowtype;
  existing_schedule public.schedules%rowtype;
  result public.schedules%rowtype;
begin
  if actor is null then
    raise exception 'not_authenticated';
  end if;

  perform 1 from public.trips trip where trip.id = p_trip_id for key share;
  if not found then
    raise exception 'trip_not_found';
  end if;

  select member.role into actor_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status;
  if actor_role is null or actor_role not in ('owner'::public.trip_role, 'editor'::public.trip_role) then
    raise exception 'trip_itinerary_write_forbidden';
  end if;

  for locked_stop in
    select stop.*
    from public.trip_stops stop
    where stop.id = any(array_remove(array[p_stop_id, p_departure_stop_id, p_arrival_stop_id], null::uuid))
    order by stop.id
    for key share
  loop
    if locked_stop.trip_id <> p_trip_id then
      raise exception 'schedule_stop_trip_mismatch';
    end if;
  end loop;

  if p_stop_id is not null and not exists (
    select 1 from public.trip_stops stop where stop.id = p_stop_id and stop.trip_id = p_trip_id
  ) then
    raise exception 'schedule_stop_trip_mismatch';
  end if;
  if p_departure_stop_id is not null and not exists (
    select 1 from public.trip_stops stop where stop.id = p_departure_stop_id and stop.trip_id = p_trip_id
  ) then
    raise exception 'schedule_departure_stop_trip_mismatch';
  end if;
  if p_arrival_stop_id is not null and not exists (
    select 1 from public.trip_stops stop where stop.id = p_arrival_stop_id and stop.trip_id = p_trip_id
  ) then
    raise exception 'schedule_arrival_stop_trip_mismatch';
  end if;

  select * into existing_schedule
  from public.schedules schedule
  where schedule.id = p_schedule_id
  for update;
  if not found then
    raise exception 'schedule_not_found';
  end if;
  if existing_schedule.trip_id <> p_trip_id then
    raise exception 'schedule_trip_mismatch';
  end if;

  select member.role into actor_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
  for update;
  if actor_role is null or actor_role not in ('owner'::public.trip_role, 'editor'::public.trip_role) then
    raise exception 'trip_itinerary_write_forbidden';
  end if;

  update public.schedules schedule
  set stop_id = p_stop_id,
      departure_stop_id = p_departure_stop_id,
      arrival_stop_id = p_arrival_stop_id,
      local_start_date = p_local_start_date,
      local_start_time = p_local_start_time,
      timezone = p_timezone,
      start_at = p_start_at,
      local_end_date = p_local_end_date,
      local_end_time = p_local_end_time,
      end_timezone = p_end_timezone,
      end_at = p_end_at,
      status = p_status,
      updated_at = now()
  where schedule.id = p_schedule_id
  returning * into result;

  return result;
end;
$$;

alter function public.upsert_trip_stop(uuid,uuid,uuid,integer,date,date,text,text) owner to postgres;
alter function public.reorder_trip_stops(uuid,uuid[]) owner to postgres;
alter function public.upsert_schedule_context(uuid,uuid,uuid,uuid,uuid,date,time,text,timestamptz,date,time,text,timestamptz,text) owner to postgres;

revoke all on function public.upsert_trip_stop(uuid,uuid,uuid,integer,date,date,text,text)
  from public, anon, service_role;
revoke all on function public.reorder_trip_stops(uuid,uuid[])
  from public, anon, service_role;
revoke all on function public.upsert_schedule_context(uuid,uuid,uuid,uuid,uuid,date,time,text,timestamptz,date,time,text,timestamptz,text)
  from public, anon, service_role;
grant execute on function public.upsert_trip_stop(uuid,uuid,uuid,integer,date,date,text,text)
  to authenticated;
grant execute on function public.reorder_trip_stops(uuid,uuid[])
  to authenticated;
grant execute on function public.upsert_schedule_context(uuid,uuid,uuid,uuid,uuid,date,time,text,timestamptz,date,time,text,timestamptz,text)
  to authenticated;

revoke all on function private.itinerary_timezone_is_valid(text) from public, anon, authenticated;
revoke all on function private.guard_trip_stop_contract() from public, anon, authenticated;
revoke all on function private.guard_schedule_context_contract() from public, anon, authenticated;

commit;
