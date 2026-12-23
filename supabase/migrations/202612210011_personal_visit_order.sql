begin;

-- NULL means no recorded selection (including imported stops). Never backfill
-- from row IDs, catalog order, or a retry whose original ordering is unknown.
alter table public.personal_visit_destinations
  add column selection_ordinal bigint check (selection_ordinal > 0);
create unique index personal_visit_selection_order
  on public.personal_visit_destinations(journey_id, selection_ordinal)
  where selection_ordinal is not null;

-- The existing normalizer emits one snapshot per JSON element, including
-- repeats. Keep ordinality out of the normalized multiset used for retries.
create function private.insert_visit_selection(p_journey uuid, p_items jsonb)
returns void language plpgsql security invoker set search_path = pg_catalog as $$
declare inserted bigint;
begin
  insert into public.personal_visit_destinations (
    journey_id, country_iso2, admin1_code, city_id_snapshot, city_name,
    latitude, longitude, timezone, visit_kind, selection_ordinal
  )
  select j.id, n.country_iso2, n.admin1_code, n.city_id_snapshot, n.city_name,
         n.latitude, n.longitude, n.timezone, 'visited', n.ordinality
  from private.normalize_personal_visit_destinations(p_items) with ordinality n
  cross join public.personal_visit_journeys j
  where j.id = p_journey and j.owner_id = auth.uid() and j.source_trip_id is null;
  get diagnostics inserted = row_count;
  if inserted <> jsonb_array_length(p_items) then raise exception 'visit_selection_incomplete'; end if;
end;
$$;
revoke all on function private.insert_visit_selection(uuid,jsonb)
  from public, anon, authenticated, service_role;

-- Replace bodies in place: keep existing writer signatures, owners, grants,
-- lock order and idempotency keys. No new public write entry point.
create or replace function public.create_manual_visit(
  p_title text, p_date_precision text, p_start_date date, p_end_date date,
  p_destinations jsonb, p_idempotency_key text
) returns uuid language plpgsql volatile security definer set search_path = pg_catalog as $$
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
  select coalesce(jsonb_agg(to_jsonb(n) order by to_jsonb(n)::text), '[]'::jsonb)
    into expected_destinations from private.normalize_personal_visit_destinations(p_destinations) n;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('personal-visit-key:' || actor::text || ':' || p_idempotency_key, 0)
  );
  select * into existing from public.personal_visit_journeys j
  where j.owner_id = actor and j.idempotency_key = p_idempotency_key for update;
  if found then
    select coalesce(jsonb_agg(to_jsonb(actual) order by to_jsonb(actual)::text), '[]'::jsonb)
    into actual_destinations from (
      select d.country_iso2, d.admin1_code, d.city_id_snapshot, d.city_name,
             d.latitude, d.longitude, d.timezone
      from public.personal_visit_destinations d where d.journey_id = existing.id
    ) actual;
    if existing.source_trip_id is not null
      or exists (select from public.personal_visit_destinations d
                 where d.journey_id = existing.id and d.source_stop_id is not null)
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
  ) returning id into strict result_id;
  perform private.insert_visit_selection(result_id, p_destinations);
  return result_id;
end;
$$;

create or replace function public.update_my_visit(
  p_journey_id uuid, p_title text, p_date_precision text, p_start_date date,
  p_end_date date, p_destinations jsonb, p_idempotency_key text
) returns uuid language plpgsql volatile security definer set search_path = pg_catalog as $$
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
  select * into journey from public.personal_visit_journeys j
  where j.id = p_journey_id and j.owner_id = actor for update;
  if not found then raise exception 'personal_visit_not_found'; end if;
  if journey.source_trip_id is not null or exists (
    select from public.personal_visit_destinations d
    where d.journey_id = journey.id and d.source_stop_id is not null
  ) then raise exception 'imported_visit_immutable'; end if;
  if exists (
    select from public.personal_visit_journeys other
    where other.owner_id = actor and other.idempotency_key = p_idempotency_key
      and other.id <> p_journey_id
  ) then raise exception 'idempotency_conflict'; end if;

  update public.personal_visit_journeys j
  set title = p_title, date_precision = p_date_precision, start_date = p_start_date,
      end_date = p_end_date, idempotency_key = p_idempotency_key
  where j.id = p_journey_id and j.owner_id = actor;
  if not found then raise exception 'personal_visit_not_found'; end if;
  delete from public.personal_visit_destinations d where d.journey_id = p_journey_id;
  perform private.insert_visit_selection(p_journey_id, p_destinations);
  return p_journey_id;
end;
$$;

create or replace function public.create_my_detailed_visits_bulk(
  p_rows jsonb, p_idempotency_key text
) returns jsonb language plpgsql volatile security definer set search_path = pg_catalog as $$
declare
  actor uuid := auth.uid();
  request jsonb := jsonb_build_object('rows', p_rows);
  prior private.personal_visit_mutations%rowtype;
  item jsonb;
  item_index integer := 0;
  selected_start date;
  selected_end date;
  result_id uuid;
  result_ids uuid[] := array[]::uuid[];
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
    if prior.mutation_kind <> 'detailed_bulk_create' or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return prior.response_payload;
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array'
    or jsonb_array_length(p_rows) not between 1 and 50 then
    raise exception 'detailed_visit_rows_invalid';
  end if;
  for item in select value from jsonb_array_elements(p_rows) loop
    if jsonb_typeof(item) <> 'object'
      or not (item ?& array['date_precision','start_date','end_date','destinations'])
      or jsonb_typeof(item -> 'date_precision') <> 'string'
      or jsonb_typeof(item -> 'start_date') <> 'string'
      or jsonb_typeof(item -> 'end_date') <> 'string'
      or jsonb_typeof(item -> 'destinations') <> 'array'
      or (item ? 'title' and jsonb_typeof(item -> 'title') not in ('string', 'null'))
      or exists (select from jsonb_object_keys(item) key
                 where key not in ('title','date_precision','start_date','end_date','destinations')) then
      raise exception 'detailed_visit_row_shape_invalid';
    end if;
    begin
      selected_start := (item ->> 'start_date')::date;
      selected_end := (item ->> 'end_date')::date;
    exception when invalid_datetime_format or datetime_field_overflow then
      raise exception 'detailed_visit_date_invalid';
    end;
    if item ->> 'date_precision' = 'unknown' then raise exception 'detailed_visit_date_required'; end if;
    perform private.validate_personal_visit_dates(item ->> 'date_precision', selected_start, selected_end);
    perform 1 from private.normalize_personal_visit_destinations(item -> 'destinations');
  end loop;

  for item in select value from jsonb_array_elements(p_rows) loop
    item_index := item_index + 1;
    insert into public.personal_visit_journeys(
      owner_id, title, date_precision, start_date, end_date, idempotency_key
    ) values (
      actor, nullif(btrim(item ->> 'title'), ''), item ->> 'date_precision',
      (item ->> 'start_date')::date, (item ->> 'end_date')::date,
      'detailed-bulk:' || p_idempotency_key || ':' || item_index::text
    ) returning id into strict result_id;
    perform private.insert_visit_selection(result_id, item -> 'destinations');
    result_ids := array_append(result_ids, result_id);
  end loop;
  response := to_jsonb(result_ids);
  insert into private.personal_visit_mutations(
    owner_id, idempotency_key, mutation_kind, request_payload, response_payload
  ) values (actor, p_idempotency_key, 'detailed_bulk_create', request, response);
  return response;
end;
$$;

-- Only the receipt and the legacy lock order are canonical. Materialize
-- the first successful caller's actual array order, not the sorted receipt.
create function private.save_quick_selection(p_city_ids uuid[], p_key text, p_convert boolean)
returns uuid language plpgsql volatile security invoker set search_path = pg_catalog as $$
declare
  actor uuid := auth.uid();
  kind text := case when p_convert then 'legacy_quick_group_convert' else 'quick_journey_create' end;
  prefix text := case when p_convert then 'legacy-quick-group:' else 'quick-journey:' end;
  request jsonb;
  prior private.personal_visit_mutations%rowtype;
  destinations jsonb;
  affected integer;
  removed integer;
  result_id uuid;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_key is null or btrim(p_key) = '' then raise exception 'idempotency_key_required'; end if;
  request := jsonb_build_object('cityIds', private.normalize_quick_visit_city_ids(p_city_ids));
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('personal-visit-key:' || actor::text || ':' || p_key, 0)
  );
  select * into prior from private.personal_visit_mutations mutation
  where mutation.owner_id = actor and mutation.idempotency_key = p_key;
  if found then
    if prior.mutation_kind <> kind or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return (prior.response_payload #>> '{}')::uuid;
  end if;
  if p_convert then
    perform q.city_id from public.personal_quick_city_visits q
    where q.owner_id = actor and q.city_id = any(p_city_ids) and q.undated_visit_count > 0
    order by q.city_id for update;
    get diagnostics affected = row_count;
    if affected <> cardinality(p_city_ids) then raise exception 'quick_visit_underflow'; end if;
  end if;

  select jsonb_agg(jsonb_build_object('country_iso2', c.country_iso2, 'city_id', c.city_id)
                   order by input.ordinality)
  into destinations
  from unnest(p_city_ids) with ordinality input(city_id, ordinality)
  join public.city_catalog c using (city_id);
  if jsonb_array_length(destinations) is distinct from cardinality(p_city_ids) then
    raise exception 'visit_city_not_found';
  end if;
  result_id := public.create_manual_visit(null, 'unknown', null, null, destinations, prefix || p_key);
  if p_convert then
    delete from public.personal_quick_city_visits q
    where q.owner_id = actor and q.city_id = any(p_city_ids) and q.undated_visit_count = 1;
    get diagnostics removed = row_count;
    update public.personal_quick_city_visits q set undated_visit_count = q.undated_visit_count - 1
    where q.owner_id = actor and q.city_id = any(p_city_ids) and q.undated_visit_count > 1;
    get diagnostics affected = row_count;
    if removed + affected <> cardinality(p_city_ids) then raise exception 'quick_visit_underflow'; end if;
  end if;
  insert into private.personal_visit_mutations(
    owner_id, idempotency_key, mutation_kind, request_payload, response_payload
  ) values (actor, p_key, kind, request, to_jsonb(result_id::text));
  return result_id;
end;
$$;
revoke all on function private.save_quick_selection(uuid[],text,boolean)
  from public, anon, authenticated, service_role;

create or replace function public.create_my_quick_visit_journey(
  p_city_ids uuid[], p_idempotency_key text
) returns uuid language sql volatile security definer set search_path = pg_catalog
return private.save_quick_selection(p_city_ids, p_idempotency_key, false);

create or replace function public.convert_my_legacy_quick_visits_to_journey(
  p_city_ids uuid[], p_idempotency_key text
) returns uuid language sql volatile security definer set search_path = pg_catalog
return private.save_quick_selection(p_city_ids, p_idempotency_key, true);

-- Localized catalog names aren't directly readable by authenticated.
create role visit_selection_reader_20261221 nologin noinherit nobypassrls;
grant visit_selection_reader_20261221 to postgres;
grant usage on schema public, private to visit_selection_reader_20261221;
grant execute on function private.destination_actor() to visit_selection_reader_20261221;
grant select (id,owner_id) on public.personal_visit_journeys to visit_selection_reader_20261221;
grant select (id,journey_id,source_stop_id,destination_id,country_iso2,admin1_code,
  city_id_snapshot,city_name,latitude,longitude,timezone,visit_kind,local_start_date,
  local_end_date,selection_ordinal) on public.personal_visit_destinations to visit_selection_reader_20261221;
grant select (city_id,name_ko) on public.curated_destination_catalog to visit_selection_reader_20261221;
create policy selection_journeys on public.personal_visit_journeys for select to visit_selection_reader_20261221
  using (owner_id = (select private.destination_actor()));
create policy selection_stops on public.personal_visit_destinations for select to visit_selection_reader_20261221
  using (exists (select from public.personal_visit_journeys j
                 where j.id = personal_visit_destinations.journey_id
                   and j.owner_id = (select private.destination_actor())));
create policy selection_labels on public.curated_destination_catalog for select to visit_selection_reader_20261221
  using ((select private.destination_actor()) is not null);

-- The mobile cursor remains the last destination UUID. Only a journey-scoped
-- read resolves that opaque anchor to its position in the current snapshot.
create or replace function public.list_my_visit_destinations(
  p_journey_id uuid default null, p_after_id uuid default null, p_limit integer default 1000
) returns table (
  id uuid, journey_id uuid, source_stop_id uuid, destination_id uuid,
  country_iso2 text, admin1_code text, city_id_snapshot uuid, city_name text,
  latitude numeric, longitude numeric, timezone text, visit_kind text,
  local_start_date date, local_end_date date
) language plpgsql stable security definer set search_path = pg_catalog as $$
declare
  actor uuid := private.destination_actor();
  anchor bigint;
begin
  if actor is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  if p_limit is null or p_limit not between 1 and 1000 then raise exception 'limit_invalid'; end if;
  if p_journey_id is not null and p_after_id is not null then
    select coalesce(d.selection_ordinal, 0) into anchor
    from public.personal_visit_destinations d join public.personal_visit_journeys j on j.id = d.journey_id
    where j.owner_id = actor and j.id = p_journey_id and d.id = p_after_id;
    if not found then raise exception 'cursor_invalid'; end if;
  end if;
  return query
    select d.id, d.journey_id, d.source_stop_id, d.destination_id, d.country_iso2,
           d.admin1_code, d.city_id_snapshot, coalesce(k.name_ko, d.city_name),
           d.latitude, d.longitude, d.timezone, d.visit_kind, d.local_start_date, d.local_end_date
    from public.personal_visit_destinations d
    join public.personal_visit_journeys j on j.id = d.journey_id
    left join public.curated_destination_catalog k on k.city_id = d.city_id_snapshot
    where j.owner_id = actor and (p_journey_id is null or d.journey_id = p_journey_id)
      and (p_after_id is null or case when p_journey_id is null then d.id > p_after_id
           else (coalesce(d.selection_ordinal, 0), d.id) > (anchor, p_after_id) end)
    order by case when p_journey_id is not null then coalesce(d.selection_ordinal, 0) end, d.id
    limit p_limit;
end;
$$;
grant create on schema public to visit_selection_reader_20261221;
alter function public.list_my_visit_destinations(uuid,uuid,integer) owner to visit_selection_reader_20261221;
revoke create on schema public from visit_selection_reader_20261221;
revoke all on function public.list_my_visit_destinations(uuid,uuid,integer)
  from public, anon, service_role;
grant execute on function public.list_my_visit_destinations(uuid,uuid,integer) to authenticated;

commit;
