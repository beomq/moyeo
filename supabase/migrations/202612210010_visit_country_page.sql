begin;

-- The importer keeps the displayed period unknown when any stop is undated.
-- Preserve a separate bound, not inferred stop dates. The only FK is to the
-- personal journey: deleting a trip cannot turn a pending visit into history.
create table private.visit_import_periods (
  journey_id uuid primary key references public.personal_visit_journeys(id) on delete cascade,
  source_start date not null,
  source_end date not null
);
alter table private.visit_import_periods enable row level security;
revoke all on private.visit_import_periods from public, anon, authenticated, service_role;

-- Runs under the existing importer after its membership/attendance locks.
-- NULL is used only by the migration for still-attached historical imports.
create function private.capture_visit_import_period(p_journey uuid)
returns bigint language sql volatile security invoker set search_path = pg_catalog as $$
  with captured as (
    insert into private.visit_import_periods(journey_id,source_start,source_end)
    select j.id, t.start_date, t.end_date
    from public.personal_visit_journeys j join public.trips t on t.id = j.source_trip_id
    where (p_journey is null or j.id = p_journey) and j.date_precision = 'unknown'
    on conflict (journey_id) do nothing
    returning journey_id
  ) select count(*) from captured
$$;

create function private.on_visit_import()
returns trigger language plpgsql security invoker set search_path = pg_catalog as $$
begin
  if private.capture_visit_import_period(new.id) <> 1 then
    raise exception 'visit_import_period_missing';
  end if;
  return new;
end;
$$;
revoke all on function private.capture_visit_import_period(uuid), private.on_visit_import()
  from public, anon, authenticated, service_role;
create trigger capture_visit_import_period after insert on public.personal_visit_journeys
  for each row when (new.source_trip_id is not null and new.date_precision = 'unknown')
  execute function private.on_visit_import();
select private.capture_visit_import_period(null);

-- The summary also needs localized catalog names unavailable to authenticated.
-- Give it only snapshot fields, never titles, source trips or write access.
create role visit_summary_20261221 nologin noinherit nobypassrls;
grant visit_summary_20261221 to postgres;
grant usage on schema public, private to visit_summary_20261221;
grant execute on function private.destination_actor() to visit_summary_20261221;
grant select (id,owner_id) on public.personal_visit_journeys to visit_summary_20261221;
grant select (journey_id,visit_kind,country_iso2,city_id_snapshot,city_name,latitude,longitude)
  on public.personal_visit_destinations to visit_summary_20261221;
grant select (owner_id,city_id,undated_visit_count) on public.personal_quick_city_visits to visit_summary_20261221;
grant select (city_id,country_iso2,name,latitude,longitude) on public.city_catalog to visit_summary_20261221;
grant select (city_id,name_ko) on public.curated_destination_catalog to visit_summary_20261221;
create policy visit_summary_journeys on public.personal_visit_journeys for select to visit_summary_20261221
  using (owner_id = (select private.destination_actor()));
create policy visit_summary_quick on public.personal_quick_city_visits for select to visit_summary_20261221
  using (owner_id = (select private.destination_actor()));
create policy visit_summary_catalog on public.city_catalog for select to visit_summary_20261221
  using ((select private.destination_actor()) is not null);
create policy visit_summary_names on public.curated_destination_catalog for select to visit_summary_20261221
  using ((select private.destination_actor()) is not null);

-- Only the summary role can read the boundary. A detached pre-upgrade
-- snapshot has no recoverable period: retain its original unknown evidence.
grant select (journey_id,source_start,source_end) on private.visit_import_periods to visit_summary_20261221;
create policy visit_summary_period on private.visit_import_periods for select to visit_summary_20261221
  using (exists (
    select from public.personal_visit_journeys j where j.id = visit_import_periods.journey_id
      and j.owner_id = (select private.destination_actor())
  ));
create function private.visit_period_reached(
  p_journey uuid, stop_end date, precision_name text, journey_end date
) returns boolean language sql stable security definer set search_path = pg_catalog
return case
  when stop_end is not null then stop_end <= current_date
  when precision_name = 'unknown' then not exists (
    select from private.visit_import_periods p where p.journey_id = p_journey
      and (p.source_start > current_date or p.source_end > current_date)
  )
  when precision_name = 'year' then extract(year from journey_end) <= extract(year from current_date)
  when precision_name = 'month' then date_trunc('month', journey_end) <= date_trunc('month', current_date)
  else journey_end <= current_date
end;
grant create on schema private to visit_summary_20261221;
alter function private.visit_period_reached(uuid,date,text,date) owner to visit_summary_20261221;
revoke create on schema private from visit_summary_20261221;

-- The picker already reads as this isolated role. Narrow its original policy;
-- authenticated retains access to the owner's unfiltered edit ledger.
grant select (date_precision,end_date) on public.personal_visit_journeys
  to destination_search_20261221, visit_summary_20261221;
grant select (local_end_date) on public.personal_visit_destinations
  to destination_search_20261221, visit_summary_20261221;
revoke all on function private.visit_period_reached(uuid,date,text,date)
  from public, anon, authenticated, service_role;
grant execute on function private.visit_period_reached(uuid,date,text,date)
  to authenticated, destination_search_20261221, visit_summary_20261221;
alter policy destination_own_visited on public.personal_visit_destinations
  to destination_search_20261221, visit_summary_20261221
  using (visit_kind = 'visited' and exists (
    select from public.personal_visit_journeys j
    where j.id = personal_visit_destinations.journey_id
      and j.owner_id = (select private.destination_actor())
      and private.visit_period_reached(j.id, personal_visit_destinations.local_end_date, j.date_precision, j.end_date)
  ));

create or replace function public.get_my_visit_summary()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare actor uuid := private.destination_actor();
begin
  if actor is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  return (
    with visits as (
      -- The destination policy above checks ownership, kind and period.
      select d.journey_id, d.country_iso2, d.city_id_snapshot as city_id,
             d.city_name, d.latitude, d.longitude, 0 as quick_count
      from public.personal_visit_destinations d
      join public.personal_visit_journeys j on j.id = d.journey_id
      where j.owner_id = actor and d.visit_kind = 'visited'
      union all
      select null, c.country_iso2, q.city_id, null, null, null, q.undated_visit_count
      from public.personal_quick_city_visits q join public.city_catalog c using (city_id)
      where q.owner_id = actor
    ), countries as (
      select country_iso2, count(distinct journey_id) as detailed,
             bool_or(quick_count > 0) as legacy
      from visits group by country_iso2
    ), cities as (
      select country_iso2, city_id, max(city_name) as snapshot_name,
             max(latitude) as lat, max(longitude) as lon,
             count(distinct journey_id) + sum(quick_count) as frequency
      from visits where city_id is not null group by country_iso2, city_id
    )
    select jsonb_build_object(
      'journeyCount', (select count(distinct journey_id) from visits),
      'countries', coalesce((select jsonb_agg(jsonb_build_object(
        'countryIso2', country_iso2, 'visitCount', greatest(detailed, legacy::int),
        'detailedJourneyCount', detailed, 'hasLegacyQuickVisits', legacy
      ) order by country_iso2) from countries), '[]'::jsonb),
      'cities', coalesce((select jsonb_agg(jsonb_build_object(
        'cityId', v.city_id, 'countryIso2', v.country_iso2,
        'cityName', coalesce(k.name_ko, c.name, v.snapshot_name),
        'latitude', coalesce(c.latitude, v.lat), 'longitude', coalesce(c.longitude, v.lon),
        'visitCount', v.frequency
      ) order by v.country_iso2, v.city_id)
      from cities v left join public.city_catalog c using (city_id)
      left join public.curated_destination_catalog k using (city_id)), '[]'::jsonb)
    )
  );
end;
$$;

-- Older clients still use the population cursor. Keep the same catalog and
-- validation, but use the current picker's RLS and legacy count semantics.
alter function private.browse_city_catalog_core(text,text,bigint,uuid,integer)
  security invoker set search_path = pg_catalog;
revoke all on function private.browse_city_catalog_core(text,text,bigint,uuid,integer)
  from public, anon, authenticated, service_role;
grant execute on function private.browse_city_catalog_core(text,text,bigint,uuid,integer)
  to destination_search_20261221;

create or replace function public.browse_curated_destinations(
  p_country_iso2 text, p_query text default null, p_after_population bigint default null,
  p_after_city_id uuid default null, p_limit integer default 30
) returns table (
  city_id uuid, country_iso2 text, admin1_code text, admin1_name text,
  name text, name_ascii text, latitude numeric, longitude numeric,
  timezone text, population bigint, personal_visit_count bigint,
  next_after_population bigint, next_after_city_id uuid,
  default_currency text, entity_type text, timezone_scope text
) language plpgsql stable security definer set search_path = pg_catalog as $$
declare actor uuid := private.destination_actor();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if (p_country_iso2 is null and coalesce(btrim(p_query),'') = '')
     or btrim(p_country_iso2) !~ '^[A-Za-z]{2}$' then raise exception 'country_iso2_invalid'; end if;
  if length(btrim(p_query)) not between 1 and 100 then raise exception 'query_invalid'; end if;
  if p_limit is null or p_limit not between 1 and 50 then raise exception 'limit_invalid'; end if;
  if (p_after_population is null) <> (p_after_city_id is null) or p_after_population < 0 then
    raise exception 'cursor_invalid';
  end if;
  -- Both legacy routes share this call. Escape LIKE after validating the
  -- original input length, doubling literal escapes before adding new ones.
  return query
    select c.city_id, c.country_iso2, c.admin1_code, c.admin1_name, c.name, c.name_ascii,
           c.latitude, c.longitude, c.timezone, c.population,
           (select count(distinct d.journey_id) from public.personal_visit_destinations d
            where d.city_id_snapshot = c.city_id and d.visit_kind = 'visited')
           + coalesce((select q.undated_visit_count from public.personal_quick_city_visits q
                       where q.owner_id = actor and q.city_id = c.city_id), 0),
           c.next_after_population, c.next_after_city_id,
           k.default_currency, k.entity_type, k.timezone_scope
    from private.browse_city_catalog_core(
      upper(btrim(p_country_iso2)),
      replace(replace(replace(p_query, E'\\', E'\\\\'), '%', E'\\%'), '_', E'\\_'),
      p_after_population, p_after_city_id, p_limit
    ) c join public.curated_destination_catalog k on k.city_id = c.city_id
    order by c.population desc, c.city_id;
end;
$$;

create or replace function public.browse_destination_cities(
  p_country_iso2 text, p_query text default null, p_after_population bigint default null,
  p_after_city_id uuid default null, p_limit integer default 30
) returns table (
  city_id uuid, country_iso2 text, admin1_code text, admin1_name text,
  name text, name_ascii text, latitude numeric, longitude numeric,
  timezone text, population bigint, personal_visit_count bigint,
  next_after_population bigint, next_after_city_id uuid
) language plpgsql stable security invoker set search_path = pg_catalog as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if p_country_iso2 is null then raise exception 'country_iso2_invalid'; end if;
  return query select c.city_id, c.country_iso2, c.admin1_code, c.admin1_name,
    c.name, c.name_ascii, c.latitude, c.longitude, c.timezone, c.population,
    c.personal_visit_count, c.next_after_population, c.next_after_city_id
  from public.browse_curated_destinations(
    p_country_iso2, p_query, p_after_population, p_after_city_id, p_limit
  ) c;
end;
$$;

grant create on schema public to visit_summary_20261221, destination_search_20261221;
alter function public.get_my_visit_summary() owner to visit_summary_20261221;
alter function public.browse_curated_destinations(text,text,bigint,uuid,integer) owner to destination_search_20261221;
revoke create on schema public from visit_summary_20261221, destination_search_20261221;
revoke all on function public.get_my_visit_summary(),
  public.browse_curated_destinations(text,text,bigint,uuid,integer),
  public.browse_destination_cities(text,text,bigint,uuid,integer)
  from public, anon, authenticated, service_role;
grant execute on function public.get_my_visit_summary(),
  public.browse_curated_destinations(text,text,bigint,uuid,integer),
  public.browse_destination_cities(text,text,bigint,uuid,integer) to authenticated;

-- Bind both private routines in the SQL body at definition time. No schema
-- USAGE or direct table privileges are added for application users.
create function private.validate_visit_page(p_iso2 text, p_limit integer)
returns void language plpgsql stable security invoker set search_path = pg_catalog as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  if p_iso2 is null or p_iso2 !~ '^[A-Z]{2}$'
     or p_limit is null or p_limit not between 1 and 30 then
    raise exception 'invalid_visit_page' using errcode = '22023';
  end if;
end;
$$;
revoke all on function private.validate_visit_page(text,integer) from public, anon, authenticated, service_role;
grant execute on function private.validate_visit_page(text,integer) to authenticated;

-- Both tables already grant authenticated SELECT under owner-only RLS.
-- Page journeys, not stops: even a journey with >1000 stops is one row.
create function public.my_visit_country_page(
  p_iso2 text,
  p_after_journey_id uuid default null,
  p_limit integer default 30
) returns jsonb
language sql stable security invoker set search_path = pg_catalog
begin atomic
    select private.validate_visit_page(p_iso2, p_limit);
    with visited as not materialized (
      select d.id, d.journey_id, d.country_iso2, d.visit_kind, d.city_id_snapshot, d.city_name
      from public.personal_visit_destinations d
      join public.personal_visit_journeys j on j.id = d.journey_id
      where j.owner_id = (select auth.uid())
        and d.country_iso2 = p_iso2 and d.visit_kind = 'visited'
        and private.visit_period_reached(j.id, d.local_end_date, j.date_precision, j.end_date)
        and (p_after_journey_id is null or d.journey_id > p_after_journey_id)
    ), candidates as (
      select distinct journey_id as id from visited order by id
      limit p_limit + 1
    ), page as (
      select id from candidates order by id limit p_limit
    )
    select jsonb_build_object(
      'rows', coalesce(jsonb_agg(jsonb_build_object(
        'journey_id', page.id,
        'destinations', (
          select jsonb_agg(to_jsonb(d) order by d.id)
          from visited d where d.journey_id = page.id
        )
      ) order by page.id), '[]'::jsonb),
      'next', case when (select count(*) from candidates) > p_limit
                   then (select id from page order by id desc limit 1) end
    ) from page;
end;

revoke all on function public.my_visit_country_page(text,uuid,integer)
  from public, anon, authenticated, service_role;
grant execute on function public.my_visit_country_page(text,uuid,integer)
  to authenticated;

-- Share needs an actual snapshot, not catalog coordinates or a legacy count.
-- Bind the private period check here; the edit ledger remains unfiltered.
create function private.validate_visit_share_page(p_limit integer)
returns void language plpgsql stable security invoker set search_path = pg_catalog as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  if p_limit is null or p_limit not between 1 and 1000 then
    raise exception 'limit_invalid' using errcode = '22023';
  end if;
end;
$$;
revoke all on function private.validate_visit_share_page(integer) from public, anon, authenticated, service_role;
grant execute on function private.validate_visit_share_page(integer) to authenticated;

create function public.list_my_visit_share_destinations(
  p_after_id uuid default null, p_limit integer default 1000
) returns table (
  id uuid, journey_id uuid, country_iso2 text, city_id_snapshot uuid,
  city_name text, latitude numeric, longitude numeric, visit_kind text
) language sql stable security invoker set search_path = pg_catalog
begin atomic
  select private.validate_visit_share_page(p_limit);
  select d.id, d.journey_id, d.country_iso2, d.city_id_snapshot,
         d.city_name, d.latitude, d.longitude, d.visit_kind
  from public.personal_visit_destinations d
  join public.personal_visit_journeys j on j.id = d.journey_id
  where j.owner_id = (select auth.uid()) and d.visit_kind = 'visited'
    and d.city_id_snapshot is not null and d.city_name ~ '[^[:space:]]'
    and d.latitude between -90 and 90 and d.longitude between -180 and 180
    and private.visit_period_reached(j.id, d.local_end_date, j.date_precision, j.end_date)
    and (p_after_id is null or d.id > p_after_id)
  order by d.id limit p_limit;
end;
revoke all on function public.list_my_visit_share_destinations(uuid,integer)
  from public, anon, authenticated, service_role;
grant execute on function public.list_my_visit_share_destinations(uuid,integer) to authenticated;

commit;
