begin;

-- A schedule without a zone of its own is Korean time, and the app shows it on
-- its Korean day. Whoever calls says by which zone it told those days apart.
-- Versions of the app that say nothing count by UTC, as this function did.
-- Only the function changes: its owner and grants stay, and no row is written.
create or replace function public.move_trip_schedule(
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
  legacy_zone text;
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
  legacy_zone := coalesce(p_context->>'legacy_timezone', 'UTC');
  if legacy_zone not in ('UTC', 'Asia/Seoul') then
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

  source_day := coalesce(moved.local_start_date::text, (moved.start_at at time zone legacy_zone)::date::text, 'undated');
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
      and coalesce(s.local_start_date::text, (s.start_at at time zone legacy_zone)::date::text, 'undated')
          in (source_day, target_day)
    order by s.id for update;

  for day_key in select jsonb_object_keys(p_expected_days) loop
    select coalesce(jsonb_object_agg(s.id, s.sort_order), '{}'),
           coalesce(jsonb_agg(s.id order by s.sort_order, s.id)
             filter (where s.id <> p_schedule_id), '[]')
      into actual, neighbors
    from public.schedules s
    where s.trip_id = p_trip_id and s.status = 'confirmed'
      and coalesce(s.local_start_date::text, (s.start_at at time zone legacy_zone)::date::text, 'undated') = day_key;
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

commit;
