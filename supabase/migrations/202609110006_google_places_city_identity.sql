begin;

create or replace function public.resolve_google_places_search_context(
  p_trip_id uuid,
  p_stop_id uuid default null,
  p_city_id uuid default null
) returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  stop_destination_id uuid;
  resolved_latitude numeric;
  resolved_longitude numeric;
begin
  if actor is null or p_trip_id is null then
    return null;
  end if;

  -- Avoid exposing or locking another trip's context, then recheck the same
  -- membership under lock after taking locks in the global itinerary order.
  if not exists (
    select 1
    from public.trip_members member
    where member.trip_id = p_trip_id
      and member.user_id = actor
      and member.status = 'accepted'::public.member_status
  ) then
    return null;
  end if;

  perform 1
  from public.trips trip
  where trip.id = p_trip_id
  for key share;
  if not found then
    return null;
  end if;

  if p_stop_id is not null then
    select stop.destination_id
      into stop_destination_id
    from public.trip_stops stop
    where stop.id = p_stop_id
      and stop.trip_id = p_trip_id
    for key share;
    if not found then
      return null;
    end if;
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
  for key share;
  if not found then
    return null;
  end if;

  if p_city_id is not null then
    select city.latitude, city.longitude
      into resolved_latitude, resolved_longitude
    from public.city_catalog city
    where city.city_id = p_city_id;
    if not found then
      return null;
    end if;
  elsif stop_destination_id is not null then
    select identity.latitude, identity.longitude
      into resolved_latitude, resolved_longitude
    from public.destination_identities identity
    where identity.id = stop_destination_id;
    if not found then
      return null;
    end if;
  end if;

  return pg_catalog.jsonb_build_object(
    'latitude', resolved_latitude,
    'longitude', resolved_longitude
  );
end;
$$;

alter function public.resolve_google_places_search_context(uuid,uuid,uuid) owner to postgres;
revoke all on function public.resolve_google_places_search_context(uuid,uuid,uuid)
  from public, anon, service_role;
grant execute on function public.resolve_google_places_search_context(uuid,uuid,uuid)
  to authenticated;

commit;
