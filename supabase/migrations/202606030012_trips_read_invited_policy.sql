drop policy if exists "trips_read_members" on public.trips;

create policy "trips_read_members_or_invited"
  on public.trips
  for select
  using (
    public.is_trip_member(id)
    or exists (
      select 1 from public.trip_invites
      where trip_invites.trip_id = trips.id
        and trip_invites.is_active = true
        and trip_invites.expires_at > now()
    )
  );
