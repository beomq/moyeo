begin;

create or replace function public.get_my_visit_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  actor uuid := auth.uid();
  result jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  select jsonb_build_object(
    'journeyCount', (
      select count(*) from public.personal_visit_journeys journey where journey.owner_id = actor
    ),
    'countries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'countryIso2', country_counts.country_iso2,
        'visitCount', greatest(country_counts.detailed_count, country_counts.has_quick)
      ) order by country_counts.country_iso2)
      from (
        select country_iso2, sum(detailed_count)::bigint detailed_count, max(has_quick)::bigint has_quick
        from (
          select destination.country_iso2, count(distinct journey.id)::bigint detailed_count, 0::bigint has_quick
          from public.personal_visit_journeys journey
          join public.personal_visit_destinations destination on destination.journey_id = journey.id
          where journey.owner_id = actor and destination.visit_kind = 'visited'
          group by destination.country_iso2
          union all
          select city.country_iso2, 0::bigint, 1::bigint
          from public.personal_quick_city_visits quick
          join public.city_catalog city on city.city_id = quick.city_id
          where quick.owner_id = actor
          group by city.country_iso2
        ) values_by_kind group by country_iso2
      ) country_counts
    ), '[]'::jsonb),
    'cities', coalesce((
      select jsonb_agg(jsonb_build_object(
        'cityId', city_counts.city_id,
        'countryIso2', city_counts.country_iso2,
        'cityName', coalesce(curated.name_ko, catalog.name, city_counts.snapshot_name),
        'latitude', coalesce(catalog.latitude, city_counts.snapshot_latitude),
        'longitude', coalesce(catalog.longitude, city_counts.snapshot_longitude),
        'visitCount', city_counts.detailed_count + city_counts.quick_count
      ) order by city_counts.country_iso2, city_counts.city_id)
      from (
        select city_id, country_iso2, sum(detailed_count)::bigint detailed_count,
               sum(quick_count)::bigint quick_count, max(snapshot_name) snapshot_name,
               max(snapshot_latitude) snapshot_latitude, max(snapshot_longitude) snapshot_longitude
        from (
          select destination.city_id_snapshot city_id, destination.country_iso2,
                 count(distinct journey.id)::bigint detailed_count, 0::bigint quick_count,
                 max(destination.city_name) snapshot_name, max(destination.latitude) snapshot_latitude,
                 max(destination.longitude) snapshot_longitude
          from public.personal_visit_journeys journey
          join public.personal_visit_destinations destination on destination.journey_id = journey.id
          where journey.owner_id = actor and destination.visit_kind = 'visited'
            and destination.city_id_snapshot is not null
          group by destination.city_id_snapshot, destination.country_iso2
          union all
          select quick.city_id, city.country_iso2, 0::bigint, quick.undated_visit_count::bigint,
                 null::text, null::numeric, null::numeric
          from public.personal_quick_city_visits quick
          join public.city_catalog city on city.city_id = quick.city_id
          where quick.owner_id = actor
        ) values_by_kind group by city_id, country_iso2
      ) city_counts
      left join public.city_catalog catalog on catalog.city_id = city_counts.city_id
      left join public.curated_destination_catalog curated on curated.city_id = city_counts.city_id
    ), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;

create function public.list_my_quick_city_visits()
returns table (
  city_id uuid,
  country_iso2 text,
  city_name text,
  timezone text,
  undated_visit_count integer,
  created_at timestamptz,
  updated_at timestamptz
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  return query
    select quick.city_id, city.country_iso2, coalesce(curated.name_ko, city.name), city.timezone,
           quick.undated_visit_count, quick.created_at, quick.updated_at
    from public.personal_quick_city_visits quick
    join public.city_catalog city on city.city_id = quick.city_id
    left join public.curated_destination_catalog curated on curated.city_id = quick.city_id
    where quick.owner_id = actor
    order by quick.updated_at desc, quick.city_id;
end;
$$;

create function public.list_my_visit_destinations(
  p_journey_id uuid default null,
  p_after_id uuid default null,
  p_limit integer default 1000
)
returns table (
  id uuid,
  journey_id uuid,
  source_stop_id uuid,
  destination_id uuid,
  country_iso2 text,
  admin1_code text,
  city_id_snapshot uuid,
  city_name text,
  latitude numeric,
  longitude numeric,
  timezone text,
  visit_kind text,
  local_start_date date,
  local_end_date date
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_limit is null or p_limit < 1 or p_limit > 1000 then raise exception 'limit_invalid'; end if;
  return query
    select destination.id, destination.journey_id, destination.source_stop_id,
           destination.destination_id, destination.country_iso2, destination.admin1_code,
           destination.city_id_snapshot, coalesce(curated.name_ko, destination.city_name),
           destination.latitude, destination.longitude, destination.timezone,
           destination.visit_kind, destination.local_start_date, destination.local_end_date
    from public.personal_visit_destinations destination
    join public.personal_visit_journeys journey on journey.id = destination.journey_id
    left join public.curated_destination_catalog curated
      on curated.city_id = destination.city_id_snapshot
    where journey.owner_id = actor
      and (p_journey_id is null or destination.journey_id = p_journey_id)
      and (p_after_id is null or destination.id > p_after_id)
    order by destination.id
    limit p_limit;
end;
$$;

alter function public.get_my_visit_summary() owner to postgres;
alter function public.list_my_quick_city_visits() owner to postgres;
alter function public.list_my_visit_destinations(uuid,uuid,integer) owner to postgres;
revoke all on function public.list_my_quick_city_visits() from public, anon, service_role;
revoke all on function public.list_my_visit_destinations(uuid,uuid,integer) from public, anon, service_role;
grant execute on function public.list_my_quick_city_visits() to authenticated;
grant execute on function public.list_my_visit_destinations(uuid,uuid,integer) to authenticated;

commit;
