begin;

create table public.personal_quick_city_visits (
  owner_id uuid not null references auth.users(id) on delete cascade,
  city_id uuid not null references public.city_catalog(city_id) on delete restrict,
  undated_visit_count integer not null check (undated_visit_count > 0 and undated_visit_count <= 10000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, city_id)
);

create index personal_quick_city_visits_city_idx
  on public.personal_quick_city_visits(city_id);

create table private.personal_visit_mutations (
  owner_id uuid not null references auth.users(id) on delete cascade,
  idempotency_key text not null check (btrim(idempotency_key) <> ''),
  mutation_kind text not null,
  request_payload jsonb not null,
  response_payload jsonb not null,
  created_at timestamptz not null default now(),
  primary key (owner_id, idempotency_key)
);

create function private.touch_personal_quick_city_visit()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger personal_quick_city_visits_touch_updated_at
  before update on public.personal_quick_city_visits
  for each row execute function private.touch_personal_quick_city_visit();

alter table public.personal_quick_city_visits enable row level security;
create policy personal_quick_city_visits_owner_select
  on public.personal_quick_city_visits for select to authenticated
  using (owner_id = auth.uid());

-- Past-travel detail cannot end in the future. Existing unknown snapshots remain
-- valid and readable; the mobile creation flow no longer offers unknown dates.
create or replace function private.validate_personal_visit_dates(
  p_date_precision text,
  p_start_date date,
  p_end_date date
) returns void
language plpgsql
stable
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
  if p_end_date > current_date then
    raise exception 'visit_future_date_invalid';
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

create function public.add_my_quick_city_visits(
  p_rows jsonb,
  p_idempotency_key text
) returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  request jsonb := jsonb_build_object('rows', p_rows);
  prior private.personal_visit_mutations%rowtype;
  item jsonb;
  selected_city uuid;
  selected_count integer;
  city_ids uuid[] := array[]::uuid[];
  visit_counts integer[] := array[]::integer[];
  response jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('personal-visit-key:' || actor::text || ':' || p_idempotency_key, 0)
  );
  select * into prior from private.personal_visit_mutations mutation
  where mutation.owner_id = actor and mutation.idempotency_key = p_idempotency_key;
  if found then
    if prior.mutation_kind <> 'quick_bulk_add' or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return prior.response_payload;
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array'
    or jsonb_array_length(p_rows) = 0 or jsonb_array_length(p_rows) > 100 then
    raise exception 'quick_visit_rows_invalid';
  end if;

  for item in select value from jsonb_array_elements(p_rows) element(value)
  loop
    if jsonb_typeof(item) <> 'object'
      or not (item ? 'city_id') or not (item ? 'visit_count')
      or exists (select 1 from jsonb_object_keys(item) key where key not in ('city_id', 'visit_count')) then
      raise exception 'quick_visit_row_shape_invalid';
    end if;
    begin
      selected_city := (item ->> 'city_id')::uuid;
      selected_count := (item ->> 'visit_count')::integer;
    exception when invalid_text_representation or numeric_value_out_of_range then
      raise exception 'quick_visit_row_value_invalid';
    end;
    if selected_count < 1 or selected_count > 10000 then
      raise exception 'quick_visit_count_invalid';
    end if;
    if selected_city = any(city_ids) then raise exception 'quick_visit_city_duplicate'; end if;
    if not exists (select 1 from public.city_catalog city where city.city_id = selected_city) then
      raise exception 'visit_city_not_found';
    end if;
    city_ids := array_append(city_ids, selected_city);
    visit_counts := array_append(visit_counts, selected_count);
  end loop;

  insert into public.personal_quick_city_visits(owner_id, city_id, undated_visit_count)
  select actor, input.city_id, input.visit_count
  from unnest(city_ids, visit_counts) input(city_id, visit_count)
  on conflict (owner_id, city_id) do update
    set undated_visit_count = personal_quick_city_visits.undated_visit_count + excluded.undated_visit_count;

  if exists (
    select 1 from public.personal_quick_city_visits quick
    where quick.owner_id = actor and quick.city_id = any(city_ids)
      and quick.undated_visit_count > 10000
  ) then raise exception 'quick_visit_count_invalid'; end if;

  select jsonb_agg(jsonb_build_object(
    'cityId', quick.city_id,
    'undatedVisitCount', quick.undated_visit_count
  ) order by quick.city_id) into response
  from public.personal_quick_city_visits quick
  where quick.owner_id = actor and quick.city_id = any(city_ids);

  insert into private.personal_visit_mutations(
    owner_id, idempotency_key, mutation_kind, request_payload, response_payload
  ) values (actor, p_idempotency_key, 'quick_bulk_add', request, response);
  return response;
end;
$$;

create function public.set_my_quick_city_visit_count(
  p_city_id uuid,
  p_undated_visit_count integer,
  p_idempotency_key text
) returns jsonb
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  request jsonb := jsonb_build_object('cityId', p_city_id, 'undatedVisitCount', p_undated_visit_count);
  prior private.personal_visit_mutations%rowtype;
  response jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then raise exception 'idempotency_key_required'; end if;
  if p_city_id is null or not exists (select 1 from public.city_catalog city where city.city_id = p_city_id) then
    raise exception 'visit_city_not_found';
  end if;
  if p_undated_visit_count is null or p_undated_visit_count < 0 or p_undated_visit_count > 10000 then
    raise exception 'quick_visit_count_invalid';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('personal-visit-key:' || actor::text || ':' || p_idempotency_key, 0)
  );
  select * into prior from private.personal_visit_mutations mutation
  where mutation.owner_id = actor and mutation.idempotency_key = p_idempotency_key;
  if found then
    if prior.mutation_kind <> 'quick_count_set' or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return prior.response_payload;
  end if;

  if p_undated_visit_count = 0 then
    delete from public.personal_quick_city_visits quick
    where quick.owner_id = actor and quick.city_id = p_city_id;
  else
    insert into public.personal_quick_city_visits(owner_id, city_id, undated_visit_count)
    values (actor, p_city_id, p_undated_visit_count)
    on conflict (owner_id, city_id) do update
      set undated_visit_count = excluded.undated_visit_count;
  end if;
  response := jsonb_build_object('cityId', p_city_id, 'undatedVisitCount', p_undated_visit_count);
  insert into private.personal_visit_mutations(owner_id, idempotency_key, mutation_kind, request_payload, response_payload)
  values (actor, p_idempotency_key, 'quick_count_set', request, response);
  return response;
end;
$$;

create function public.convert_my_quick_city_visit(
  p_city_id uuid,
  p_title text,
  p_date_precision text,
  p_start_date date,
  p_end_date date,
  p_idempotency_key text
) returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  request jsonb := jsonb_build_object(
    'cityId', p_city_id, 'title', p_title, 'datePrecision', p_date_precision,
    'startDate', p_start_date, 'endDate', p_end_date
  );
  prior private.personal_visit_mutations%rowtype;
  city public.city_catalog%rowtype;
  result_id uuid;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then raise exception 'idempotency_key_required'; end if;
  if p_date_precision = 'unknown' then raise exception 'quick_conversion_date_required'; end if;
  perform private.validate_personal_visit_dates(p_date_precision, p_start_date, p_end_date);
  select * into city from public.city_catalog candidate where candidate.city_id = p_city_id;
  if not found then raise exception 'visit_city_not_found'; end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('personal-visit-key:' || actor::text || ':' || p_idempotency_key, 0)
  );
  select * into prior from private.personal_visit_mutations mutation
  where mutation.owner_id = actor and mutation.idempotency_key = p_idempotency_key;
  if found then
    if prior.mutation_kind <> 'quick_convert' or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return (prior.response_payload #>> '{}')::uuid;
  end if;

  perform 1 from public.personal_quick_city_visits quick
  where quick.owner_id = actor and quick.city_id = p_city_id
    and quick.undated_visit_count > 0
  for update;
  if not found then raise exception 'quick_visit_underflow'; end if;

  insert into public.personal_visit_journeys(
    owner_id, title, date_precision, start_date, end_date, idempotency_key
  ) values (
    actor, p_title, p_date_precision, p_start_date, p_end_date,
    'quick-conversion:' || p_idempotency_key
  ) returning id into result_id;

  insert into public.personal_visit_destinations(
    journey_id, country_iso2, admin1_code, city_id_snapshot, city_name,
    latitude, longitude, timezone, visit_kind
  ) values (
    result_id, city.country_iso2, city.admin1_code, city.city_id, city.name,
    city.latitude, city.longitude, city.timezone, 'visited'
  );

  delete from public.personal_quick_city_visits quick
  where quick.owner_id = actor and quick.city_id = p_city_id
    and quick.undated_visit_count = 1;
  if not found then
    update public.personal_quick_city_visits quick
    set undated_visit_count = quick.undated_visit_count - 1
    where quick.owner_id = actor and quick.city_id = p_city_id;
  end if;

  insert into private.personal_visit_mutations(owner_id, idempotency_key, mutation_kind, request_payload, response_payload)
  values (actor, p_idempotency_key, 'quick_convert', request, to_jsonb(result_id::text));
  return result_id;
end;
$$;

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
        'visitCount', city_counts.detailed_count + city_counts.quick_count
      ) order by city_counts.country_iso2, city_counts.city_id)
      from (
        select city_id, country_iso2, sum(detailed_count)::bigint detailed_count, sum(quick_count)::bigint quick_count
        from (
          select destination.city_id_snapshot city_id, destination.country_iso2,
                 count(distinct journey.id)::bigint detailed_count, 0::bigint quick_count
          from public.personal_visit_journeys journey
          join public.personal_visit_destinations destination on destination.journey_id = journey.id
          where journey.owner_id = actor and destination.visit_kind = 'visited'
            and destination.city_id_snapshot is not null
          group by destination.city_id_snapshot, destination.country_iso2
          union all
          select quick.city_id, city.country_iso2, 0::bigint, quick.undated_visit_count::bigint
          from public.personal_quick_city_visits quick
          join public.city_catalog city on city.city_id = quick.city_id
          where quick.owner_id = actor
        ) values_by_kind group by city_id, country_iso2
      ) city_counts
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
declare actor uuid := auth.uid();
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_country_iso2 is null or btrim(p_country_iso2) !~ '^[A-Za-z]{2}$' then raise exception 'country_iso2_invalid'; end if;
  if p_query is not null and (length(btrim(p_query)) < 1 or length(btrim(p_query)) > 100) then raise exception 'query_invalid'; end if;
  if p_limit is null or p_limit < 1 or p_limit > 50 then raise exception 'limit_invalid'; end if;
  if (p_after_population is null) <> (p_after_city_id is null) or p_after_population < 0 then raise exception 'cursor_invalid'; end if;
  return query
    select core.city_id, core.country_iso2, core.admin1_code, core.admin1_name,
           core.name, core.name_ascii, core.latitude, core.longitude, core.timezone, core.population,
           ((select count(distinct journey.id)
             from public.personal_visit_journeys journey
             join public.personal_visit_destinations destination on destination.journey_id = journey.id
             where journey.owner_id = actor and destination.visit_kind = 'visited'
               and destination.city_id_snapshot = core.city_id)
            + coalesce((select quick.undated_visit_count
                        from public.personal_quick_city_visits quick
                        where quick.owner_id = actor and quick.city_id = core.city_id), 0))::bigint,
           core.next_after_population, core.next_after_city_id
    from private.browse_city_catalog_core(
      upper(btrim(p_country_iso2)), p_query, p_after_population, p_after_city_id, p_limit
    ) core;
end;
$$;

create or replace function public.drain_account_erasure_queues(p_subject_id uuid, p_owned_trip_ids uuid[])
returns boolean language plpgsql security definer set search_path = pg_catalog, public, private as $$
begin
  delete from private.personal_visit_mutations mutation where mutation.owner_id = p_subject_id;
  delete from public.personal_quick_city_visits quick where quick.owner_id = p_subject_id;
  delete from public.personal_visit_journeys journey where journey.owner_id = p_subject_id;
  delete from private.trip_deletion_jobs job
  where job.requested_by = p_subject_id or job.trip_id = any(coalesce(p_owned_trip_ids, array[]::uuid[]));
  return true;
end;
$$;

create or replace function public.account_erasure_queue_residue(p_subject_id uuid, p_owned_trip_ids uuid[])
returns boolean language sql security definer set search_path = pg_catalog, public, private as $$
  select exists (select 1 from private.trip_deletion_jobs job where job.requested_by = p_subject_id or job.trip_id = any(coalesce(p_owned_trip_ids, array[]::uuid[])))
    or exists (select 1 from private.personal_visit_mutations mutation where mutation.owner_id = p_subject_id)
    or exists (select 1 from public.personal_quick_city_visits quick where quick.owner_id = p_subject_id)
    or exists (select 1 from public.personal_visit_journeys journey where journey.owner_id = p_subject_id)
    or exists (select 1 from public.personal_visit_destinations destination join public.personal_visit_journeys journey on journey.id = destination.journey_id where journey.owner_id = p_subject_id);
$$;

alter function private.validate_personal_visit_dates(text,date,date) owner to postgres;
alter function private.touch_personal_quick_city_visit() owner to postgres;
alter function public.add_my_quick_city_visits(jsonb,text) owner to postgres;
alter function public.set_my_quick_city_visit_count(uuid,integer,text) owner to postgres;
alter function public.convert_my_quick_city_visit(uuid,text,text,date,date,text) owner to postgres;

revoke all on public.personal_quick_city_visits from public, anon, authenticated;
grant select on public.personal_quick_city_visits to authenticated;
grant all on public.personal_quick_city_visits to service_role;
revoke all on private.personal_visit_mutations from public, anon, authenticated;

revoke all on function private.touch_personal_quick_city_visit() from public, anon, authenticated;
revoke all on function public.add_my_quick_city_visits(jsonb,text) from public, anon, service_role;
revoke all on function public.set_my_quick_city_visit_count(uuid,integer,text) from public, anon, service_role;
revoke all on function public.convert_my_quick_city_visit(uuid,text,text,date,date,text) from public, anon, service_role;
grant execute on function public.add_my_quick_city_visits(jsonb,text) to authenticated;
grant execute on function public.set_my_quick_city_visit_count(uuid,integer,text) to authenticated;
grant execute on function public.convert_my_quick_city_visit(uuid,text,text,date,date,text) to authenticated;

commit;
