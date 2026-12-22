begin;

create or replace function private.normalize_personal_visit_destinations(p_destinations jsonb)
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
  unknown_timezones text[];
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
    if requested_timezone is not null then
      -- EXCEPT deduplicates names and scans the catalog once per list.
      -- Defer errors to the original row, and skip the scan for unzoned lists.
      if unknown_timezones is null then
        unknown_timezones := array(
          select btrim(element.value ->> 'timezone')
          from jsonb_array_elements(p_destinations) element(value)
          where jsonb_typeof(element.value -> 'timezone') = 'string'
          except
          select zone.name from pg_catalog.pg_timezone_names zone
        );
      end if;
      if requested_timezone = any(unknown_timezones) then
        raise exception 'unknown_timezone';
      end if;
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

commit;
