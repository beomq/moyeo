begin;

-- Date preference is intentionally separate from stop_attendance. Attendance is
-- confirmed participation consumed by visit history; this table is planning UI.
create table public.personal_itinerary_preferences (
  trip_id uuid not null references public.trips(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  start_date date,
  end_date date,
  updated_at timestamptz not null default now(),
  primary key (trip_id, user_id),
  constraint personal_itinerary_date_shape check (
    (start_date is null and end_date is null)
    or (start_date is not null and end_date is not null and end_date >= start_date)
  )
);

create index personal_itinerary_preferences_user_idx
  on public.personal_itinerary_preferences(user_id, trip_id);

alter table public.personal_itinerary_preferences enable row level security;

create policy personal_itinerary_preferences_read_self
  on public.personal_itinerary_preferences for select to authenticated
  using (user_id = auth.uid() and public.is_trip_member(trip_id));

create policy personal_itinerary_preferences_insert_self
  on public.personal_itinerary_preferences for insert to authenticated
  with check (user_id = auth.uid() and public.is_trip_member(trip_id));

create policy personal_itinerary_preferences_update_self
  on public.personal_itinerary_preferences for update to authenticated
  using (user_id = auth.uid() and public.is_trip_member(trip_id))
  with check (user_id = auth.uid() and public.is_trip_member(trip_id));

create function private.write_personal_itinerary(
  p_trip_id uuid,
  p_user_id uuid,
  p_start_date date,
  p_end_date date
) returns public.personal_itinerary_preferences
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $$
declare
  trip_row public.trips%rowtype;
  result public.personal_itinerary_preferences%rowtype;
begin
  select * into trip_row from public.trips where id = p_trip_id for key share;
  if not found then raise exception 'trip_not_found'; end if;

  if (p_start_date is null) <> (p_end_date is null) then
    raise exception 'personal_itinerary_date_pair_required';
  end if;
  if p_start_date is not null and (
    p_end_date < p_start_date
    or p_start_date < trip_row.start_date
    or p_end_date > trip_row.end_date
  ) then
    raise exception 'personal_itinerary_outside_trip';
  end if;

  perform 1 from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = p_user_id
    and member.status = 'accepted'::public.member_status
  for share;
  if not found then raise exception 'personal_itinerary_member_not_accepted'; end if;

  insert into public.personal_itinerary_preferences (
    trip_id, user_id, start_date, end_date, updated_at
  ) values (
    p_trip_id, p_user_id, p_start_date, p_end_date, now()
  )
  on conflict (trip_id, user_id) do update
  set start_date = excluded.start_date,
      end_date = excluded.end_date,
      updated_at = now()
  returning * into result;
  return result;
end;
$$;

create function public.set_my_personal_itinerary(
  p_trip_id uuid,
  p_start_date date,
  p_end_date date
) returns public.personal_itinerary_preferences
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  return private.write_personal_itinerary(
    p_trip_id, actor, p_start_date, p_end_date
  );
end;
$$;

-- Minimal management API: owner/editor screens can list and write selected
-- accepted members without weakening the self-scoped personal endpoint/policy.
create function public.list_trip_personal_itineraries(
  p_trip_id uuid
) returns setof public.personal_itinerary_preferences
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
begin
  perform 1 from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = auth.uid()
    and member.status = 'accepted'::public.member_status
    and member.role in ('owner'::public.trip_role, 'editor'::public.trip_role);
  if not found then raise exception 'personal_itinerary_management_forbidden'; end if;
  return query
  select preference.*
  from public.personal_itinerary_preferences preference
  where preference.trip_id = p_trip_id
  order by preference.user_id;
end;
$$;

create function public.set_member_personal_itinerary(
  p_trip_id uuid,
  p_user_id uuid,
  p_start_date date,
  p_end_date date
) returns public.personal_itinerary_preferences
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  perform 1 from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
    and member.role in ('owner'::public.trip_role, 'editor'::public.trip_role)
  for share;
  if not found then raise exception 'personal_itinerary_management_forbidden'; end if;
  return private.write_personal_itinerary(
    p_trip_id, p_user_id, p_start_date, p_end_date
  );
end;
$$;

alter function private.write_personal_itinerary(uuid,uuid,date,date) owner to postgres;
alter function public.set_my_personal_itinerary(uuid,date,date) owner to postgres;
alter function public.list_trip_personal_itineraries(uuid) owner to postgres;
alter function public.set_member_personal_itinerary(uuid,uuid,date,date) owner to postgres;

revoke all on public.personal_itinerary_preferences from public, anon, authenticated;
grant select, insert, update on public.personal_itinerary_preferences to authenticated;
grant all on public.personal_itinerary_preferences to service_role;

revoke all on function private.write_personal_itinerary(uuid,uuid,date,date)
  from public, anon, authenticated, service_role;
revoke all on function public.set_my_personal_itinerary(uuid,date,date)
  from public, anon, service_role;
revoke all on function public.list_trip_personal_itineraries(uuid)
  from public, anon, service_role;
revoke all on function public.set_member_personal_itinerary(uuid,uuid,date,date)
  from public, anon, service_role;
grant execute on function public.set_my_personal_itinerary(uuid,date,date)
  to authenticated;
grant execute on function public.list_trip_personal_itineraries(uuid)
  to authenticated;
grant execute on function public.set_member_personal_itinerary(uuid,uuid,date,date)
  to authenticated;

commit;
