begin;

create table public.personal_visit_journeys (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  source_trip_id uuid references public.trips(id) on delete set null,
  title text,
  date_precision text not null check (date_precision in ('day', 'month', 'year', 'unknown')),
  start_date date,
  end_date date,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint personal_visit_journey_dates check (
    (date_precision = 'unknown' and start_date is null and end_date is null)
    or (
      date_precision <> 'unknown'
      and start_date is not null
      and end_date is not null
      and end_date >= start_date
    )
  ),
  constraint personal_visit_journey_idempotency_key_nonblank
    check (btrim(idempotency_key) <> ''),
  unique (owner_id, idempotency_key)
);

create unique index personal_visit_journeys_owner_source_trip_unique
  on public.personal_visit_journeys(owner_id, source_trip_id)
  where source_trip_id is not null;
create index personal_visit_journeys_owner_created_idx
  on public.personal_visit_journeys(owner_id, created_at desc, id);

create table public.personal_visit_destinations (
  id uuid primary key default gen_random_uuid(),
  journey_id uuid not null references public.personal_visit_journeys(id) on delete cascade,
  source_stop_id uuid,
  destination_id uuid references public.destination_identities(id) on delete set null,
  country_iso2 text not null check (country_iso2 ~ '^[A-Z]{2}$'),
  admin1_code text,
  city_id_snapshot uuid,
  city_name text,
  latitude numeric check (latitude between -90 and 90),
  longitude numeric check (longitude between -180 and 180),
  timezone text,
  visit_kind text not null check (visit_kind in ('visited', 'transit')),
  local_start_date date,
  local_end_date date,
  constraint personal_visit_destination_dates check (
    (local_start_date is null and local_end_date is null)
    or (
      local_start_date is not null
      and local_end_date is not null
      and local_end_date >= local_start_date
    )
  ),
  constraint personal_visit_destination_coordinates check (
    (latitude is null) = (longitude is null)
  ),
  unique (journey_id, source_stop_id)
);

create index personal_visit_destinations_journey_idx
  on public.personal_visit_destinations(journey_id);
create index personal_visit_destinations_city_count_idx
  on public.personal_visit_destinations(city_id_snapshot, journey_id)
  where visit_kind = 'visited' and city_id_snapshot is not null;
create index personal_visit_destinations_country_count_idx
  on public.personal_visit_destinations(country_iso2, journey_id)
  where visit_kind = 'visited';

create function private.validate_personal_visit_dates(
  p_date_precision text,
  p_start_date date,
  p_end_date date
) returns void
language plpgsql
immutable
set search_path = pg_catalog
as $$
begin
  if p_date_precision is null
    or p_date_precision not in ('day', 'month', 'year', 'unknown') then
    raise exception 'visit_date_precision_invalid';
  end if;

  if p_date_precision = 'unknown' then
    if p_start_date is not null or p_end_date is not null then
      raise exception 'visit_unknown_dates_must_be_null';
    end if;
    return;
  end if;

  if p_start_date is null or p_end_date is null or p_end_date < p_start_date then
    raise exception 'visit_date_range_invalid';
  end if;

  if p_date_precision = 'month'
    and (
      extract(day from p_start_date) <> 1
      or p_end_date <> (date_trunc('month', p_end_date) + interval '1 month - 1 day')::date
    ) then
    raise exception 'visit_month_range_invalid';
  end if;

  if p_date_precision = 'year'
    and (
      extract(month from p_start_date) <> 1
      or extract(day from p_start_date) <> 1
      or extract(month from p_end_date) <> 12
      or extract(day from p_end_date) <> 31
    ) then
    raise exception 'visit_year_range_invalid';
  end if;
end;
$$;

create function private.normalize_personal_visit_destinations(p_destinations jsonb)
returns table (
  country_iso2 text,
  admin1_code text,
  city_id_snapshot uuid,
  city_name text,
  latitude numeric,
  longitude numeric,
  timezone text
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $$
declare
  item jsonb;
  selected public.city_catalog%rowtype;
  normalized_country text;
  selected_city_id uuid;
  raw_label text;
  requested_timezone text;
begin
  if p_destinations is null
    or jsonb_typeof(p_destinations) <> 'array'
    or jsonb_array_length(p_destinations) = 0 then
    raise exception 'visit_destinations_invalid';
  end if;

  for item in select value from jsonb_array_elements(p_destinations) element(value)
  loop
    if jsonb_typeof(item) <> 'object'
      or exists (
        select 1
        from jsonb_object_keys(item) key
        where key not in ('country_iso2', 'city_id', 'raw_label', 'timezone')
      )
      or not (item ? 'country_iso2')
      or jsonb_typeof(item -> 'country_iso2') <> 'string'
      or (item ? 'city_id' and jsonb_typeof(item -> 'city_id') <> 'string')
      or (item ? 'raw_label' and jsonb_typeof(item -> 'raw_label') <> 'string')
      or (item ? 'timezone' and jsonb_typeof(item -> 'timezone') <> 'string') then
      raise exception 'visit_destination_shape_invalid';
    end if;

    normalized_country := upper(btrim(item ->> 'country_iso2'));
    if normalized_country !~ '^[A-Z]{2}$'
      or not exists (
        select 1 from public.country_catalog country
        where country.iso2 = normalized_country
      ) then
      raise exception 'visit_country_not_found';
    end if;

    raw_label := nullif(btrim(item ->> 'raw_label'), '');
    requested_timezone := nullif(btrim(item ->> 'timezone'), '');
    if item ? 'raw_label' and raw_label is null then
      raise exception 'visit_raw_label_invalid';
    end if;
    if item ? 'timezone' and requested_timezone is null then
      raise exception 'visit_timezone_invalid';
    end if;
    if requested_timezone is not null and not exists (
      select 1 from pg_catalog.pg_timezone_names zone
      where zone.name = requested_timezone
    ) then
      raise exception 'unknown_timezone';
    end if;

    if item ? 'city_id' then
      begin
        selected_city_id := (item ->> 'city_id')::uuid;
      exception when invalid_text_representation then
        raise exception 'visit_city_id_invalid';
      end;
      select * into selected
      from public.city_catalog city
      where city.city_id = selected_city_id
        and city.country_iso2 = normalized_country;
      if not found then
        raise exception 'visit_city_not_found';
      end if;

      country_iso2 := selected.country_iso2;
      admin1_code := selected.admin1_code;
      city_id_snapshot := selected.city_id;
      city_name := selected.name;
      latitude := selected.latitude;
      longitude := selected.longitude;
      timezone := selected.timezone;
    else
      country_iso2 := normalized_country;
      admin1_code := null;
      city_id_snapshot := null;
      city_name := raw_label;
      latitude := null;
      longitude := null;
      timezone := requested_timezone;
    end if;
    return next;
  end loop;
end;
$$;

create function private.touch_personal_visit_journey()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger personal_visit_journeys_touch_updated_at
  before update on public.personal_visit_journeys
  for each row execute function private.touch_personal_visit_journey();

alter table public.personal_visit_journeys enable row level security;
alter table public.personal_visit_destinations enable row level security;

create policy personal_visit_journeys_owner_select
  on public.personal_visit_journeys for select to authenticated
  using (owner_id = auth.uid());
create policy personal_visit_destinations_owner_select
  on public.personal_visit_destinations for select to authenticated
  using (exists (
    select 1 from public.personal_visit_journeys journey
    where journey.id = personal_visit_destinations.journey_id
      and journey.owner_id = auth.uid()
  ));
create function public.create_manual_visit(
  p_title text,
  p_date_precision text,
  p_start_date date,
  p_end_date date,
  p_destinations jsonb,
  p_idempotency_key text
) returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  existing public.personal_visit_journeys%rowtype;
  result_id uuid;
  expected_destinations jsonb;
  actual_destinations jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required';
  end if;
  perform private.validate_personal_visit_dates(p_date_precision, p_start_date, p_end_date);

  select coalesce(jsonb_agg(to_jsonb(normalized) order by to_jsonb(normalized)::text), '[]'::jsonb)
  into expected_destinations
  from private.normalize_personal_visit_destinations(p_destinations) normalized;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('personal-visit-key:' || actor::text || ':' || p_idempotency_key, 0)
  );
  select * into existing
  from public.personal_visit_journeys journey
  where journey.owner_id = actor
    and journey.idempotency_key = p_idempotency_key
  for update;

  if found then
    select coalesce(jsonb_agg(to_jsonb(actual) order by to_jsonb(actual)::text), '[]'::jsonb)
    into actual_destinations
    from (
      select destination.country_iso2, destination.admin1_code,
             destination.city_id_snapshot, destination.city_name,
             destination.latitude, destination.longitude, destination.timezone
      from public.personal_visit_destinations destination
      where destination.journey_id = existing.id
    ) actual;
    if existing.source_trip_id is not null
      or exists (
        select 1
        from public.personal_visit_destinations destination
        where destination.journey_id = existing.id
          and destination.source_stop_id is not null
      )
      or existing.title is distinct from p_title
      or existing.date_precision is distinct from p_date_precision
      or existing.start_date is distinct from p_start_date
      or existing.end_date is distinct from p_end_date
      or actual_destinations is distinct from expected_destinations then
      raise exception 'idempotency_conflict';
    end if;
    return existing.id;
  end if;

  insert into public.personal_visit_journeys (
    owner_id, title, date_precision, start_date, end_date, idempotency_key
  ) values (
    actor, p_title, p_date_precision, p_start_date, p_end_date, p_idempotency_key
  ) returning id into result_id;

  insert into public.personal_visit_destinations (
    journey_id, country_iso2, admin1_code, city_id_snapshot, city_name,
    latitude, longitude, timezone, visit_kind
  )
  select result_id, normalized.country_iso2, normalized.admin1_code,
         normalized.city_id_snapshot, normalized.city_name, normalized.latitude,
         normalized.longitude, normalized.timezone, 'visited'
  from private.normalize_personal_visit_destinations(p_destinations) normalized;

  return result_id;
end;
$$;

create function public.update_my_visit(
  p_journey_id uuid,
  p_title text,
  p_date_precision text,
  p_start_date date,
  p_end_date date,
  p_destinations jsonb,
  p_idempotency_key text
) returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  journey public.personal_visit_journeys%rowtype;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required';
  end if;
  perform private.validate_personal_visit_dates(p_date_precision, p_start_date, p_end_date);
  perform 1 from private.normalize_personal_visit_destinations(p_destinations);

  select * into journey
  from public.personal_visit_journeys existing
  where existing.id = p_journey_id
    and existing.owner_id = actor
  for update;
  if not found then raise exception 'personal_visit_not_found'; end if;
  if journey.source_trip_id is not null or exists (
    select 1
    from public.personal_visit_destinations destination
    where destination.journey_id = journey.id
      and destination.source_stop_id is not null
  ) then
    raise exception 'imported_visit_immutable';
  end if;
  if exists (
    select 1 from public.personal_visit_journeys other
    where other.owner_id = actor
      and other.idempotency_key = p_idempotency_key
      and other.id <> p_journey_id
  ) then
    raise exception 'idempotency_conflict';
  end if;

  update public.personal_visit_journeys existing
  set title = p_title,
      date_precision = p_date_precision,
      start_date = p_start_date,
      end_date = p_end_date,
      idempotency_key = p_idempotency_key
  where existing.id = p_journey_id;

  delete from public.personal_visit_destinations destination
  where destination.journey_id = p_journey_id;
  insert into public.personal_visit_destinations (
    journey_id, country_iso2, admin1_code, city_id_snapshot, city_name,
    latitude, longitude, timezone, visit_kind
  )
  select p_journey_id, normalized.country_iso2, normalized.admin1_code,
         normalized.city_id_snapshot, normalized.city_name, normalized.latitude,
         normalized.longitude, normalized.timezone, 'visited'
  from private.normalize_personal_visit_destinations(p_destinations) normalized;

  return p_journey_id;
end;
$$;

create function public.delete_my_visit(p_journey_id uuid)
returns boolean
language plpgsql
volatile
security definer
set search_path = pg_catalog, public
as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  delete from public.personal_visit_journeys journey
  where journey.id = p_journey_id and journey.owner_id = actor;
  return found;
end;
$$;

create function public.import_confirmed_trip_visit(
  p_trip_id uuid,
  p_stop_ids uuid[],
  p_idempotency_key text
) returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  trip_row public.trips%rowtype;
  existing public.personal_visit_journeys%rowtype;
  result_id uuid;
  selected_count integer;
  selected_min_date date;
  selected_max_date date;
  selected_precision text;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required';
  end if;
  if p_stop_ids is null or cardinality(p_stop_ids) = 0 or array_position(p_stop_ids, null) is not null then
    raise exception 'visit_stop_ids_invalid';
  end if;
  if (select count(distinct stop_id) from unnest(p_stop_ids) stop_id) <> cardinality(p_stop_ids) then
    raise exception 'visit_stop_ids_duplicate';
  end if;

  select * into trip_row
  from public.trips trip
  where trip.id = p_trip_id
  for key share;
  if not found then raise exception 'trip_not_found'; end if;

  perform stop.id
  from public.trip_stops stop
  where stop.id = any(p_stop_ids)
  order by stop.id
  for update;
  get diagnostics selected_count = row_count;
  if selected_count <> cardinality(p_stop_ids) or exists (
    select 1 from public.trip_stops stop
    where stop.id = any(p_stop_ids)
      and (stop.trip_id <> p_trip_id or stop.visit_kind <> 'visit')
  ) then
    raise exception 'visit_stops_not_importable';
  end if;

  perform 1
  from public.trip_members member
  where member.trip_id = p_trip_id
    and member.user_id = actor
    and member.status = 'accepted'::public.member_status
  for update;
  if not found then raise exception 'trip_visit_import_forbidden'; end if;

  perform attendance.stop_id
  from public.stop_attendance attendance
  where attendance.stop_id = any(p_stop_ids)
    and attendance.user_id = actor
    and attendance.status = 'attending'
  order by attendance.stop_id
  for update;
  get diagnostics selected_count = row_count;
  if selected_count <> cardinality(p_stop_ids) then
    raise exception 'visit_attendance_not_confirmed';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('personal-visit-source:' || actor::text || ':' || p_trip_id::text, 0)
  );
  select * into existing
  from public.personal_visit_journeys journey
  where journey.owner_id = actor
    and (journey.source_trip_id = p_trip_id or journey.idempotency_key = p_idempotency_key)
  order by (journey.source_trip_id = p_trip_id) desc
  limit 1
  for update;
  if found then
    if existing.source_trip_id = p_trip_id
      and existing.idempotency_key = p_idempotency_key
      and (select count(*) from public.personal_visit_destinations destination where destination.journey_id = existing.id) = cardinality(p_stop_ids)
      and not exists (
        select 1 from unnest(p_stop_ids) stop_id
        where not exists (
          select 1 from public.personal_visit_destinations destination
          where destination.journey_id = existing.id
            and destination.source_stop_id = stop_id
        )
      ) then
      return existing.id;
    end if;
    raise exception 'idempotency_conflict';
  end if;

  select min(stop.local_start_date), max(stop.local_end_date),
         case when count(*) filter (where stop.local_start_date is null or stop.local_end_date is null) = 0
              then 'day' else 'unknown' end
  into selected_min_date, selected_max_date, selected_precision
  from public.trip_stops stop
  where stop.id = any(p_stop_ids);
  if selected_precision = 'unknown' then
    selected_min_date := null;
    selected_max_date := null;
  end if;

  insert into public.personal_visit_journeys (
    owner_id, source_trip_id, title, date_precision, start_date, end_date, idempotency_key
  ) values (
    actor, p_trip_id, trip_row.title, selected_precision,
    selected_min_date, selected_max_date, p_idempotency_key
  ) returning id into result_id;

  insert into public.personal_visit_destinations (
    journey_id, source_stop_id, destination_id, country_iso2, admin1_code,
    city_id_snapshot, city_name, latitude, longitude, timezone, visit_kind,
    local_start_date, local_end_date
  )
  select result_id, stop.id, identity.id, identity.country_iso2,
         identity.admin1_code, identity.city_id,
         coalesce(identity.city_name, identity.raw_label),
         identity.latitude, identity.longitude,
         coalesce(stop.timezone, identity.timezone), 'visited',
         stop.local_start_date, stop.local_end_date
  from public.trip_stops stop
  join public.destination_identities identity on identity.id = stop.destination_id
  where stop.id = any(p_stop_ids)
  order by stop.id;

  return result_id;
end;
$$;

create function public.get_my_visit_summary()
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
      select count(*) from public.personal_visit_journeys journey
      where journey.owner_id = actor
    ),
    'countries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'countryIso2', counts.country_iso2,
        'visitCount', counts.visit_count
      ) order by counts.country_iso2)
      from (
        select destination.country_iso2, count(distinct journey.id) as visit_count
        from public.personal_visit_journeys journey
        join public.personal_visit_destinations destination on destination.journey_id = journey.id
        where journey.owner_id = actor and destination.visit_kind = 'visited'
        group by destination.country_iso2
      ) counts
    ), '[]'::jsonb),
    'cities', coalesce((
      select jsonb_agg(jsonb_build_object(
        'cityId', counts.city_id_snapshot,
        'countryIso2', counts.country_iso2,
        'visitCount', counts.visit_count
      ) order by counts.country_iso2, counts.city_id_snapshot)
      from (
        select destination.city_id_snapshot, destination.country_iso2,
               count(distinct journey.id) as visit_count
        from public.personal_visit_journeys journey
        join public.personal_visit_destinations destination on destination.journey_id = journey.id
        where journey.owner_id = actor
          and destination.visit_kind = 'visited'
          and destination.city_id_snapshot is not null
        group by destination.city_id_snapshot, destination.country_iso2
      ) counts
    ), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;

create or replace function public.browse_destination_cities(
  p_country_iso2 text,
  p_query text default null,
  p_after_population bigint default null,
  p_after_city_id uuid default null,
  p_limit integer default 30
) returns table (
  city_id uuid, country_iso2 text, admin1_code text, admin1_name text,
  name text, name_ascii text, latitude numeric, longitude numeric,
  timezone text, population bigint, personal_visit_count bigint,
  next_after_population bigint, next_after_city_id uuid
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_country_iso2 is null or btrim(p_country_iso2) !~ '^[A-Za-z]{2}$' then raise exception 'country_iso2_invalid'; end if;
  if p_query is not null and (length(btrim(p_query)) < 1 or length(btrim(p_query)) > 100) then raise exception 'query_invalid'; end if;
  if p_limit is null or p_limit < 1 or p_limit > 50 then raise exception 'limit_invalid'; end if;
  if (p_after_population is null) <> (p_after_city_id is null) or p_after_population < 0 then raise exception 'cursor_invalid'; end if;
  return query
    select core.city_id, core.country_iso2, core.admin1_code, core.admin1_name,
           core.name, core.name_ascii, core.latitude, core.longitude,
           core.timezone, core.population,
           (
             select count(distinct journey.id)
             from public.personal_visit_journeys journey
             join public.personal_visit_destinations destination
               on destination.journey_id = journey.id
             where journey.owner_id = actor
               and destination.visit_kind = 'visited'
               and destination.city_id_snapshot = core.city_id
           )::bigint,
           core.next_after_population, core.next_after_city_id
    from private.browse_city_catalog_core(
      upper(btrim(p_country_iso2)), p_query,
      p_after_population, p_after_city_id, p_limit
    ) core;
end;
$$;

create or replace function public.drain_account_erasure_queues(
  p_subject_id uuid,
  p_owned_trip_ids uuid[]
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  delete from public.personal_visit_journeys journey
  where journey.owner_id = p_subject_id;

  delete from private.trip_deletion_jobs job
  where job.requested_by = p_subject_id
    or job.trip_id = any(coalesce(p_owned_trip_ids, array[]::uuid[]));

  return true;
end;
$$;

create or replace function public.account_erasure_queue_residue(
  p_subject_id uuid,
  p_owned_trip_ids uuid[]
)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1
    from private.trip_deletion_jobs job
    where job.requested_by = p_subject_id
      or job.trip_id = any(coalesce(p_owned_trip_ids, array[]::uuid[]))
  ) or exists (
    select 1
    from public.personal_visit_journeys journey
    where journey.owner_id = p_subject_id
  ) or exists (
    select 1
    from public.personal_visit_destinations destination
    join public.personal_visit_journeys journey
      on journey.id = destination.journey_id
    where journey.owner_id = p_subject_id
  );
$$;

alter function private.validate_personal_visit_dates(text,date,date) owner to postgres;
alter function private.normalize_personal_visit_destinations(jsonb) owner to postgres;
alter function private.touch_personal_visit_journey() owner to postgres;
alter function public.create_manual_visit(text,text,date,date,jsonb,text) owner to postgres;
alter function public.update_my_visit(uuid,text,text,date,date,jsonb,text) owner to postgres;
alter function public.delete_my_visit(uuid) owner to postgres;
alter function public.import_confirmed_trip_visit(uuid,uuid[],text) owner to postgres;
alter function public.get_my_visit_summary() owner to postgres;
alter function public.browse_destination_cities(text,text,bigint,uuid,integer) owner to postgres;

revoke all on public.personal_visit_journeys, public.personal_visit_destinations
  from public, anon, authenticated;
grant select on public.personal_visit_journeys,
  public.personal_visit_destinations to authenticated;
grant all on public.personal_visit_journeys, public.personal_visit_destinations
  to service_role;

revoke all on function private.validate_personal_visit_dates(text,date,date)
  from public, anon, authenticated;
revoke all on function private.normalize_personal_visit_destinations(jsonb)
  from public, anon, authenticated;
revoke all on function private.touch_personal_visit_journey()
  from public, anon, authenticated;

revoke all on function public.create_manual_visit(text,text,date,date,jsonb,text)
  from public, anon, service_role;
revoke all on function public.update_my_visit(uuid,text,text,date,date,jsonb,text)
  from public, anon, service_role;
revoke all on function public.delete_my_visit(uuid)
  from public, anon, service_role;
revoke all on function public.import_confirmed_trip_visit(uuid,uuid[],text)
  from public, anon, service_role;
revoke all on function public.get_my_visit_summary()
  from public, anon, service_role;
revoke all on function public.browse_destination_cities(text,text,bigint,uuid,integer)
  from public, anon, service_role;

grant execute on function public.create_manual_visit(text,text,date,date,jsonb,text)
  to authenticated;
grant execute on function public.update_my_visit(uuid,text,text,date,date,jsonb,text)
  to authenticated;
grant execute on function public.delete_my_visit(uuid)
  to authenticated;
grant execute on function public.import_confirmed_trip_visit(uuid,uuid[],text)
  to authenticated;
grant execute on function public.get_my_visit_summary()
  to authenticated;
grant execute on function public.browse_destination_cities(text,text,bigint,uuid,integer)
  to authenticated;

commit;
