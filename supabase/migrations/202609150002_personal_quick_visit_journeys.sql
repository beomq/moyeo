begin;

create function private.normalize_quick_visit_city_ids(p_city_ids uuid[])
returns jsonb
language plpgsql
stable
set search_path = pg_catalog, public
as $$
declare
  canonical_ids jsonb;
  selected_count integer;
begin
  if p_city_ids is null
    or cardinality(p_city_ids) = 0
    or cardinality(p_city_ids) > 100
    or array_position(p_city_ids, null) is not null then
    raise exception 'quick_journey_city_ids_invalid';
  end if;
  if (select count(distinct city_id) from unnest(p_city_ids) city_id)
    <> cardinality(p_city_ids) then
    raise exception 'quick_journey_city_ids_duplicate';
  end if;

  select count(*), jsonb_agg(to_jsonb(city.city_id::text) order by city.city_id)
  into selected_count, canonical_ids
  from public.city_catalog city
  where city.city_id = any(p_city_ids);
  if selected_count <> cardinality(p_city_ids) then
    raise exception 'visit_city_not_found';
  end if;
  return canonical_ids;
end;
$$;

create function public.create_my_quick_visit_journey(
  p_city_ids uuid[],
  p_idempotency_key text
) returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  canonical_ids jsonb;
  request jsonb;
  destinations jsonb;
  prior private.personal_visit_mutations%rowtype;
  result_id uuid;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required';
  end if;

  canonical_ids := private.normalize_quick_visit_city_ids(p_city_ids);
  request := jsonb_build_object('cityIds', canonical_ids);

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
    if prior.mutation_kind <> 'quick_journey_create'
      or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return (prior.response_payload #>> '{}')::uuid;
  end if;

  select jsonb_agg(
    jsonb_build_object(
      'country_iso2', city.country_iso2,
      'city_id', city.city_id::text
    ) order by city.city_id
  )
  into destinations
  from public.city_catalog city
  where city.city_id = any(p_city_ids);

  result_id := public.create_manual_visit(
    null,
    'unknown',
    null,
    null,
    destinations,
    'quick-journey:' || p_idempotency_key
  );

  insert into private.personal_visit_mutations(
    owner_id, idempotency_key, mutation_kind, request_payload, response_payload
  ) values (
    actor, p_idempotency_key, 'quick_journey_create', request,
    to_jsonb(result_id::text)
  );
  return result_id;
end;
$$;

create function public.convert_my_legacy_quick_visits_to_journey(
  p_city_ids uuid[],
  p_idempotency_key text
) returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, private
as $$
declare
  actor uuid := auth.uid();
  canonical_ids jsonb;
  request jsonb;
  destinations jsonb;
  prior private.personal_visit_mutations%rowtype;
  selected_count integer;
  result_id uuid;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'idempotency_key_required';
  end if;

  canonical_ids := private.normalize_quick_visit_city_ids(p_city_ids);
  request := jsonb_build_object('cityIds', canonical_ids);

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
    if prior.mutation_kind <> 'legacy_quick_group_convert'
      or prior.request_payload is distinct from request then
      raise exception 'idempotency_conflict';
    end if;
    return (prior.response_payload #>> '{}')::uuid;
  end if;

  perform quick.city_id
  from public.personal_quick_city_visits quick
  where quick.owner_id = actor
    and quick.city_id = any(p_city_ids)
    and quick.undated_visit_count > 0
  order by quick.city_id
  for update;
  get diagnostics selected_count = row_count;
  if selected_count <> cardinality(p_city_ids) then
    raise exception 'quick_visit_underflow';
  end if;

  select jsonb_agg(
    jsonb_build_object(
      'country_iso2', city.country_iso2,
      'city_id', city.city_id::text
    ) order by city.city_id
  )
  into destinations
  from public.city_catalog city
  where city.city_id = any(p_city_ids);

  result_id := public.create_manual_visit(
    null,
    'unknown',
    null,
    null,
    destinations,
    'legacy-quick-group:' || p_idempotency_key
  );

  delete from public.personal_quick_city_visits quick
  where quick.owner_id = actor
    and quick.city_id = any(p_city_ids)
    and quick.undated_visit_count = 1;
  update public.personal_quick_city_visits quick
  set undated_visit_count = quick.undated_visit_count - 1
  where quick.owner_id = actor
    and quick.city_id = any(p_city_ids)
    and quick.undated_visit_count > 1;

  insert into private.personal_visit_mutations(
    owner_id, idempotency_key, mutation_kind, request_payload, response_payload
  ) values (
    actor, p_idempotency_key, 'legacy_quick_group_convert', request,
    to_jsonb(result_id::text)
  );
  return result_id;
end;
$$;

-- visitCount remains the deployed compatibility field. New clients can use
-- detailedJourneyCount as the exact journey-backed count and treat legacy
-- presence separately without inventing a journey count.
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
        'visitCount', greatest(country_counts.detailed_count, country_counts.has_quick),
        'detailedJourneyCount', country_counts.detailed_count,
        'hasLegacyQuickVisits', country_counts.has_quick > 0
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

alter function private.normalize_quick_visit_city_ids(uuid[]) owner to postgres;
alter function public.create_my_quick_visit_journey(uuid[],text) owner to postgres;
alter function public.convert_my_legacy_quick_visits_to_journey(uuid[],text) owner to postgres;
alter function public.get_my_visit_summary() owner to postgres;

revoke all on function private.normalize_quick_visit_city_ids(uuid[])
  from public, anon, authenticated;
revoke all on function public.create_my_quick_visit_journey(uuid[],text)
  from public, anon, service_role;
revoke all on function public.convert_my_legacy_quick_visits_to_journey(uuid[],text)
  from public, anon, service_role;
grant execute on function public.create_my_quick_visit_journey(uuid[],text)
  to authenticated;
grant execute on function public.convert_my_legacy_quick_visits_to_journey(uuid[],text)
  to authenticated;

commit;
