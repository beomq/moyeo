begin;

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

  if p_date_precision = 'day' and p_end_date > current_date then
    raise exception 'visit_future_date_invalid';
  end if;
  if p_date_precision = 'month' then
    if extract(day from p_start_date) <> 1
      or p_end_date <> (date_trunc('month', p_end_date) + interval '1 month - 1 day')::date then
      raise exception 'visit_month_range_invalid';
    end if;
    if date_trunc('month', p_end_date) > date_trunc('month', current_date) then
      raise exception 'visit_future_date_invalid';
    end if;
  end if;
  if p_date_precision = 'year' then
    if extract(month from p_start_date) <> 1
      or extract(day from p_start_date) <> 1
      or extract(month from p_end_date) <> 12
      or extract(day from p_end_date) <> 31 then
      raise exception 'visit_year_range_invalid';
    end if;
    if extract(year from p_end_date) > extract(year from current_date) then
      raise exception 'visit_future_date_invalid';
    end if;
  end if;
end;
$$;

create function public.create_my_detailed_visits_bulk(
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
  item_index integer := 0;
  selected_precision text;
  selected_start date;
  selected_end date;
  selected_title text;
  result_id uuid;
  result_ids uuid[] := array[]::uuid[];
  response jsonb;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'personal-visit-key:' || actor::text || ':' || p_idempotency_key,
      0
    )
  );
  select * into prior
  from private.personal_visit_mutations mutation
  where mutation.owner_id = actor
    and mutation.idempotency_key = p_idempotency_key;
  if found then
    if prior.mutation_kind <> 'detailed_bulk_create'
      or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return prior.response_payload;
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array'
    or jsonb_array_length(p_rows) = 0
    or jsonb_array_length(p_rows) > 50 then
    raise exception 'detailed_visit_rows_invalid';
  end if;

  -- Validate every row and destination before the first write so malformed
  -- batches have no observable partial effect.
  for item in select value from jsonb_array_elements(p_rows) element(value)
  loop
    if jsonb_typeof(item) <> 'object'
      or not (item ? 'date_precision')
      or not (item ? 'start_date')
      or not (item ? 'end_date')
      or not (item ? 'destinations')
      or jsonb_typeof(item -> 'date_precision') <> 'string'
      or jsonb_typeof(item -> 'start_date') <> 'string'
      or jsonb_typeof(item -> 'end_date') <> 'string'
      or jsonb_typeof(item -> 'destinations') <> 'array'
      or (
        item ? 'title'
        and jsonb_typeof(item -> 'title') not in ('string', 'null')
      )
      or exists (
        select 1 from jsonb_object_keys(item) key
        where key not in (
          'title', 'date_precision', 'start_date', 'end_date', 'destinations'
        )
      ) then
      raise exception 'detailed_visit_row_shape_invalid';
    end if;

    selected_precision := item ->> 'date_precision';
    selected_title := nullif(btrim(item ->> 'title'), '');
    begin
      selected_start := (item ->> 'start_date')::date;
      selected_end := (item ->> 'end_date')::date;
    exception when invalid_datetime_format or datetime_field_overflow then
      raise exception 'detailed_visit_date_invalid';
    end;
    if selected_precision = 'unknown' then
      raise exception 'detailed_visit_date_required';
    end if;
    perform private.validate_personal_visit_dates(
      selected_precision,
      selected_start,
      selected_end
    );
    perform 1
    from private.normalize_personal_visit_destinations(item -> 'destinations');
  end loop;

  for item in select value from jsonb_array_elements(p_rows) element(value)
  loop
    item_index := item_index + 1;
    selected_precision := item ->> 'date_precision';
    selected_title := nullif(btrim(item ->> 'title'), '');
    selected_start := (item ->> 'start_date')::date;
    selected_end := (item ->> 'end_date')::date;

    insert into public.personal_visit_journeys(
      owner_id, title, date_precision, start_date, end_date, idempotency_key
    ) values (
      actor,
      selected_title,
      selected_precision,
      selected_start,
      selected_end,
      'detailed-bulk:' || p_idempotency_key || ':' || item_index::text
    ) returning id into result_id;

    insert into public.personal_visit_destinations(
      journey_id, country_iso2, admin1_code, city_id_snapshot, city_name,
      latitude, longitude, timezone, visit_kind
    )
    select result_id, normalized.country_iso2, normalized.admin1_code,
           normalized.city_id_snapshot, normalized.city_name,
           normalized.latitude, normalized.longitude, normalized.timezone,
           'visited'
    from private.normalize_personal_visit_destinations(
      item -> 'destinations'
    ) normalized;

    result_ids := array_append(result_ids, result_id);
  end loop;

  select jsonb_agg(id::text order by ordinal)
  into response
  from unnest(result_ids) with ordinality result(id, ordinal);

  insert into private.personal_visit_mutations(
    owner_id, idempotency_key, mutation_kind, request_payload, response_payload
  ) values (
    actor, p_idempotency_key, 'detailed_bulk_create', request, response
  );
  return response;
end;
$$;

alter function private.validate_personal_visit_dates(text,date,date)
  owner to postgres;
revoke all on function private.validate_personal_visit_dates(text,date,date)
  from public, anon, authenticated;

alter function public.create_my_detailed_visits_bulk(jsonb,text)
  owner to postgres;
revoke all on function public.create_my_detailed_visits_bulk(jsonb,text)
  from public, anon, service_role;
grant execute on function public.create_my_detailed_visits_bulk(jsonb,text)
  to authenticated;

commit;
