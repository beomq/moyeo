begin;

-- created_by remains immutable attribution. Current ownership and every
-- owner-only capability are derived from the single accepted owner membership.
do $$
begin
  if exists (
    select 1
    from public.trips trip
    where (
      select count(*)
      from public.trip_members member
      where member.trip_id = trip.id
        and member.status = 'accepted'::public.member_status
        and member.role = 'owner'::public.trip_role
    ) <> 1
  ) then
    raise exception 'trip_owner_invariant_existing_data';
  end if;
end;
$$;

create or replace function private.guard_trip_single_owner()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  affected_trip_id uuid := coalesce(new.trip_id, old.trip_id);
begin
  -- Cascading trip deletion legitimately removes the owner with the trip.
  if not exists (select 1 from public.trips trip where trip.id = affected_trip_id) then
    return null;
  end if;

  if (
    select count(*)
    from public.trip_members member
    where member.trip_id = affected_trip_id
      and member.status = 'accepted'::public.member_status
      and member.role = 'owner'::public.trip_role
  ) <> 1 then
    raise exception 'trip_must_have_exactly_one_owner';
  end if;

  return null;
end;
$$;

alter function private.guard_trip_single_owner() owner to postgres;
revoke all on function private.guard_trip_single_owner()
  from public, anon, authenticated;

drop trigger if exists trip_single_owner_guard on public.trip_members;
create constraint trigger trip_single_owner_guard
  after insert or update or delete on public.trip_members
  deferrable initially deferred
  for each row execute function private.guard_trip_single_owner();

alter table public.trips
  alter column created_by drop not null;
alter table public.trips
  drop constraint trips_created_by_fkey;
alter table public.trips
  add constraint trips_created_by_fkey
  foreign key (created_by) references public.profiles(id) on delete set null;

create or replace function private.guard_trip_creator_attribution()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  if new.created_by is not distinct from old.created_by then
    return new;
  end if;
  -- The profiles FK invokes this trigger recursively while erasing the
  -- historical creator. Attribution may disappear, but cannot be reassigned.
  if new.created_by is null and pg_catalog.pg_trigger_depth() > 1 then
    return new;
  end if;
  raise exception 'trip_creator_attribution_immutable';
end;
$$;

alter function private.guard_trip_creator_attribution() owner to postgres;
revoke all on function private.guard_trip_creator_attribution()
  from public, anon, authenticated;
drop trigger if exists trip_creator_attribution_guard on public.trips;
create trigger trip_creator_attribution_guard
  before update on public.trips
  for each row execute function private.guard_trip_creator_attribution();

-- New trips are created atomically by create_trip_with_owner. Do not expose a
-- direct authenticated insert path that could commit an ownerless trip.
drop policy if exists "trips_insert_owner" on public.trips;

-- Direct member administration can manage only non-owner rows. Promotion and
-- replacement of an owner must go through the serialized transfer RPC below.
drop policy if exists "members_manage_owner" on public.trip_members;
drop policy if exists "members_insert_by_owner" on public.trip_members;
drop policy if exists "members_update_by_owner" on public.trip_members;

create policy "members_insert_by_owner"
  on public.trip_members for insert to authenticated
  with check (
    public.trip_role(trip_id) = 'owner'
    and user_id <> auth.uid()
    and role in ('editor'::public.trip_role, 'viewer'::public.trip_role)
  );

create policy "members_update_by_owner"
  on public.trip_members for update to authenticated
  using (
    public.trip_role(trip_id) = 'owner'
    and user_id <> auth.uid()
    and role <> 'owner'::public.trip_role
  )
  with check (
    public.trip_role(trip_id) = 'owner'
    and user_id <> auth.uid()
    and role in ('editor'::public.trip_role, 'viewer'::public.trip_role)
  );

create or replace function public.transfer_trip_ownership(
  p_trip_id uuid,
  p_new_owner_id uuid
)
returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  target_role public.trip_role;
begin
  if actor_id is null then
    raise exception 'not_authenticated';
  end if;
  if p_new_owner_id is null or p_new_owner_id = actor_id then
    raise exception 'trip_owner_transfer_target_invalid';
  end if;

  -- This row serializes transfers with each other and with lifecycle deletion.
  perform 1
  from public.trips trip
  where trip.id = p_trip_id
  for update;
  if not found then
    raise exception 'trip_not_found';
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor_id
    and member.status = 'accepted'::public.member_status
    and member.role = 'owner'::public.trip_role
  for update;
  if not found then
    raise exception 'trip_owner_required';
  end if;

  select member.role
  into target_role
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = p_new_owner_id
    and member.status = 'accepted'::public.member_status
  for update;
  if not found or target_role not in (
    'editor'::public.trip_role,
    'viewer'::public.trip_role
  ) then
    raise exception 'trip_owner_transfer_target_not_accepted';
  end if;

  update public.trip_members member
  set role = case
    when member.user_id = actor_id then 'editor'::public.trip_role
    else 'owner'::public.trip_role
  end
  where member.trip_id = p_trip_id
    and member.user_id in (actor_id, p_new_owner_id);

  if found then
    set constraints trip_single_owner_guard immediate;
  end if;

  return p_new_owner_id;
end;
$$;

alter function public.transfer_trip_ownership(uuid, uuid) owner to postgres;
revoke all on function public.transfer_trip_ownership(uuid, uuid)
  from public, anon, service_role;
grant execute on function public.transfer_trip_ownership(uuid, uuid)
  to authenticated;

-- One explicit predicate governs every shared itinerary write surface. It is
-- intentionally separate from personal attendance/date recording.
create or replace function public.can_manage_trip_itinerary(p_trip_id uuid)
returns boolean
language sql
volatile
security definer
set search_path = pg_catalog, public
as $$
  select auth.uid() is not null and exists (
    select 1
    from public.trip_members member
    where member.trip_id = p_trip_id
      and member.user_id = auth.uid()
      and member.status = 'accepted'::public.member_status
      and member.role in ('owner'::public.trip_role, 'editor'::public.trip_role)
  )
$$;

alter function public.can_manage_trip_itinerary(uuid) owner to postgres;
revoke all on function public.can_manage_trip_itinerary(uuid)
  from public, anon, authenticated;
grant execute on function public.can_manage_trip_itinerary(uuid)
  to authenticated;

drop policy if exists "schedules_insert_editor" on public.schedules;
drop policy if exists "schedules_update_editor_owner" on public.schedules;
drop policy if exists "schedules_delete_editor_owner" on public.schedules;
create policy "schedules_insert_itinerary_managers"
  on public.schedules for insert to authenticated
  with check (public.can_manage_trip_itinerary(trip_id));
create policy "schedules_update_itinerary_managers"
  on public.schedules for update to authenticated
  using (public.can_manage_trip_itinerary(trip_id))
  with check (public.can_manage_trip_itinerary(trip_id));
create policy "schedules_delete_itinerary_managers"
  on public.schedules for delete to authenticated
  using (public.can_manage_trip_itinerary(trip_id));

drop policy if exists "trip_stops_insert_editors" on public.trip_stops;
drop policy if exists "trip_stops_update_editors" on public.trip_stops;
drop policy if exists "trip_stops_delete_editors" on public.trip_stops;
create policy "trip_stops_insert_itinerary_managers"
  on public.trip_stops for insert to authenticated
  with check (public.can_manage_trip_itinerary(trip_id));
create policy "trip_stops_update_itinerary_managers"
  on public.trip_stops for update to authenticated
  using (public.can_manage_trip_itinerary(trip_id))
  with check (public.can_manage_trip_itinerary(trip_id));
create policy "trip_stops_delete_itinerary_managers"
  on public.trip_stops for delete to authenticated
  using (public.can_manage_trip_itinerary(trip_id));

commit;
