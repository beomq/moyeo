begin;

create role schedule_mover_20261221 nologin noinherit nobypassrls;
grant schedule_mover_20261221 to postgres;
grant usage on schema public, private to schedule_mover_20261221;
-- The previous migration's private identity accessor exposes only auth.uid().
grant execute on function private.settlement_actor(), public.can_manage_trip_itinerary(uuid),
  public.is_trip_member(uuid), public.trip_role(uuid) to schedule_mover_20261221;

-- SELECT FOR UPDATE needs an UPDATE column grant. Restrictive checks prevent
-- writes even when the caller also matches a permissive owner policy.
grant select (id), update (id) on public.trips to schedule_mover_20261221;
grant select (trip_id,user_id), update (id) on public.trip_members to schedule_mover_20261221;
create policy schedule_move_trip_read on public.trips for select to schedule_mover_20261221
  using (public.can_manage_trip_itinerary(id));
create policy schedule_move_trip_lock on public.trips for update to schedule_mover_20261221
  using (public.can_manage_trip_itinerary(id)) with check (false);
create policy schedule_move_trip_readonly on public.trips as restrictive for update to schedule_mover_20261221
  using (true) with check (false);
create policy schedule_move_member_lock on public.trip_members for update to schedule_mover_20261221
  using (user_id = private.settlement_actor() and public.can_manage_trip_itinerary(trip_id))
  with check (false);
create policy schedule_move_member_self on public.trip_members as restrictive for select to schedule_mover_20261221
  using (user_id = private.settlement_actor() and public.can_manage_trip_itinerary(trip_id));

grant select (id,trip_id,status,sort_order,local_start_date,local_end_date,start_at,end_at),
  update (sort_order,local_start_date,local_end_date,start_at,end_at,updated_at)
  on public.schedules to schedule_mover_20261221;
create policy schedule_move_confirmed on public.schedules as restrictive for select to schedule_mover_20261221
  using (status = 'confirmed' and public.can_manage_trip_itinerary(trip_id));
create policy schedule_move_update on public.schedules for update to schedule_mover_20261221
  using (status = 'confirmed' and public.can_manage_trip_itinerary(trip_id))
  with check (status = 'confirmed' and public.can_manage_trip_itinerary(trip_id));

-- expected_days: {day: {id: old_order}}, including {} for an empty day.
-- ordered_days: {day: [id,...]}. Only the dragged ID may change groups.
-- The client resolves ambiguous wall times. The existing context constraint
-- validates BOTH instants against the stored zones and clocks after the update.
create function public.move_trip_schedule(
  p_trip_id uuid,
  p_schedule_id uuid,
  p_expected_days jsonb,
  p_ordered_days jsonb,
  p_context jsonb
) returns jsonb
language plpgsql volatile security definer
set search_path = pg_catalog
set timezone = 'UTC'
set datestyle = 'ISO, YMD'
as $$
declare
  actor uuid := private.settlement_actor();
  moved record;
  source_day text;
  target_day text;
  day_key text;
  actual jsonb;
  neighbors jsonb;
  delta integer;
  result jsonb;
begin
  if actor is null or not public.can_manage_trip_itinerary(p_trip_id) then
    raise exception 'trip_itinerary_write_forbidden' using errcode = '42501';
  end if;
  -- Serialize with other moves, itinerary edits and membership changes.
  perform 1 from public.trips t where t.id = p_trip_id for update;
  if not found then
    raise exception 'trip_itinerary_write_forbidden' using errcode = '42501';
  end if;
  perform 1 from public.trip_members m
    where m.trip_id = p_trip_id and m.user_id = actor for update;
  if not found or not public.can_manage_trip_itinerary(p_trip_id) then
    raise exception 'trip_itinerary_write_forbidden' using errcode = '42501';
  end if;

  if jsonb_typeof(p_expected_days) is distinct from 'object'
    or jsonb_typeof(p_ordered_days) is distinct from 'object'
    or jsonb_typeof(p_context) is distinct from 'object'
    or not (p_context ?& array['start_at','end_at','local_end_date']) then
    raise exception 'schedule_move_invalid';
  end if;
  select s.id, s.sort_order, s.local_start_date, s.local_end_date, s.start_at, s.end_at
    into moved from public.schedules s
    where s.trip_id = p_trip_id and s.id = p_schedule_id
      and s.status = 'confirmed' for update;
  if not found
    or moved.start_at is distinct from (p_context->>'start_at')::timestamptz
    or moved.end_at is distinct from (p_context->>'end_at')::timestamptz
    or moved.local_end_date is distinct from (p_context->>'local_end_date')::date then
    raise exception 'schedule_move_stale';
  end if;

  source_day := coalesce(moved.local_start_date::text, moved.start_at::date::text, 'undated');
  -- A competing move may already have taken the item out of the source day.
  if (p_expected_days->source_day->(moved.id::text)) is distinct from to_jsonb(moved.sort_order) then
    raise exception 'schedule_move_stale';
  end if;
  select d.key into target_day from jsonb_each(p_ordered_days) d
    where d.value @> jsonb_build_array(p_schedule_id);
  if target_day is null
    or (source_day = 'undated') <> (target_day = 'undated')
    or not (p_ordered_days ? source_day)
    or not (p_expected_days ?& array[source_day, target_day])
    or p_expected_days - array[source_day, target_day] <> '{}'
    or p_ordered_days - array[source_day, target_day] <> '{}'
    or (target_day <> 'undated' and
        (target_day !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or target_day::date::text <> target_day)) then
    raise exception 'schedule_move_invalid';
  end if;

  perform 1 from public.schedules s
    where s.trip_id = p_trip_id and s.status = 'confirmed'
      and coalesce(s.local_start_date::text, s.start_at::date::text, 'undated')
          in (source_day, target_day)
    order by s.id for update;

  for day_key in select jsonb_object_keys(p_expected_days) loop
    select coalesce(jsonb_object_agg(s.id, s.sort_order), '{}'),
           coalesce(jsonb_agg(s.id order by s.sort_order, s.id)
             filter (where s.id <> p_schedule_id), '[]')
      into actual, neighbors
    from public.schedules s
    where s.trip_id = p_trip_id and s.status = 'confirmed'
      and coalesce(s.local_start_date::text, s.start_at::date::text, 'undated') = day_key;
    if actual is distinct from p_expected_days->day_key then
      raise exception 'schedule_move_stale';
    end if;
    if jsonb_typeof(p_ordered_days->day_key) <> 'array'
      or (p_ordered_days->day_key) - p_schedule_id::text <> neighbors
      or jsonb_array_length(p_ordered_days->day_key) <>
        jsonb_array_length(neighbors) + (day_key = target_day)::integer then
      raise exception 'schedule_move_invalid';
    end if;
  end loop;

  if source_day <> target_day then
    delta := target_day::date - source_day::date;
    if moved.local_start_date is null then
      moved.start_at := moved.start_at + delta * interval '1 day';
    else
      moved.local_start_date := moved.local_start_date + delta;
      moved.start_at := (p_context->>'new_start_at')::timestamptz;
    end if;
    if moved.local_end_date is null then
      moved.end_at := moved.end_at + delta * interval '1 day';
    else
      moved.local_end_date := moved.local_end_date + delta;
      moved.end_at := (p_context->>'new_end_at')::timestamptz;
    end if;
  end if;

  with positions as (
    select entry.id::uuid, entry.position
    from jsonb_each(p_ordered_days) d
    cross join lateral jsonb_array_elements_text(d.value) with ordinality entry(id, position)
  ), saved as (
    update public.schedules s
    set sort_order = p.position,
        local_start_date = case when s.id = moved.id then moved.local_start_date else s.local_start_date end,
        local_end_date = case when s.id = moved.id then moved.local_end_date else s.local_end_date end,
        start_at = case when s.id = moved.id then moved.start_at else s.start_at end,
        end_at = case when s.id = moved.id then moved.end_at else s.end_at end,
        updated_at = now()
    from positions p
    where s.id = p.id and s.trip_id = p_trip_id and s.status = 'confirmed'
    returning s.id, s.trip_id, s.sort_order, s.local_start_date, s.local_end_date,
              s.start_at, s.end_at
  )
  select jsonb_agg(saved) into result from saved;
  if jsonb_array_length(result) is distinct from
    (select sum(jsonb_array_length(d.value)) from jsonb_each(p_ordered_days) d) then
    raise exception 'schedule_move_stale';
  end if;
  return result;
end;
$$;

grant create on schema public to schedule_mover_20261221;
alter function public.move_trip_schedule(uuid,uuid,jsonb,jsonb,jsonb) owner to schedule_mover_20261221;
revoke create on schema public from schedule_mover_20261221;
revoke all on function public.move_trip_schedule(uuid,uuid,jsonb,jsonb,jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.move_trip_schedule(uuid,uuid,jsonb,jsonb,jsonb)
  to authenticated;

commit;
