begin;

create table public.curated_country_catalog (
  iso2 text primary key references public.country_catalog(iso2),
  name_en text not null check (btrim(name_en) <> ''),
  default_currency text not null references public.currency_catalog(code),
  updated_at timestamptz not null default now()
);

create table public.curated_destination_catalog (
  city_id uuid primary key references public.city_catalog(city_id),
  curated_destination_id uuid not null unique,
  country_iso2 text not null references public.curated_country_catalog(iso2),
  name_ko text not null check (btrim(name_ko) <> ''),
  name_ascii text not null check (btrim(name_ascii) <> ''),
  entity_type text not null check (btrim(entity_type) <> ''),
  identity_source text not null check (btrim(identity_source) <> ''),
  identity_source_id text not null check (btrim(identity_source_id) <> ''),
  default_currency text not null references public.currency_catalog(code),
  timezone_scope text not null default 'representative_point'
    check (timezone_scope in ('locality','representative_point')),
  coordinate_timezone_semantics text not null check (btrim(coordinate_timezone_semantics) <> ''),
  updated_at timestamptz not null default now(),
  unique (identity_source, identity_source_id)
);
create index curated_destination_country_browse
  on public.curated_destination_catalog(country_iso2, city_id);

alter table public.curated_country_catalog enable row level security;
alter table public.curated_destination_catalog enable row level security;
revoke all on public.curated_country_catalog, public.curated_destination_catalog
  from public, anon, authenticated;
grant all on public.curated_country_catalog, public.curated_destination_catalog to service_role;

create or replace function private.browse_city_catalog_core(
  p_country_iso2 text,
  p_query text default null,
  p_after_population bigint default null,
  p_after_city_id uuid default null,
  p_limit integer default 30
) returns table (
  city_id uuid, country_iso2 text, admin1_code text, admin1_name text,
  name text, name_ascii text, latitude numeric, longitude numeric,
  timezone text, population bigint, next_after_population bigint,
  next_after_city_id uuid
) language sql stable security definer set search_path = pg_catalog, public, private as $$
  select c.city_id, curated.country_iso2, c.admin1_code, c.admin1_name,
         curated.name_ko, curated.name_ascii, c.latitude, c.longitude,
         c.timezone, c.population, c.population, c.city_id
  from public.curated_destination_catalog curated
  join public.city_catalog c on c.city_id = curated.city_id
  where curated.country_iso2 = upper(btrim(p_country_iso2))
    and (p_query is null or exists (
      select 1 from public.city_aliases a
      where a.city_id = c.city_id
        and a.normalized_alias like '%' || lower(btrim(p_query)) || '%'
    ))
    and (p_after_population is null or c.population < p_after_population
      or (c.population = p_after_population and c.city_id > p_after_city_id))
  order by c.population desc, c.city_id
  limit p_limit
$$;

create function public.browse_curated_destinations(
  p_country_iso2 text,
  p_query text default null,
  p_after_population bigint default null,
  p_after_city_id uuid default null,
  p_limit integer default 30
) returns table (
  city_id uuid, country_iso2 text, admin1_code text, admin1_name text,
  name text, name_ascii text, latitude numeric, longitude numeric,
  timezone text, population bigint, personal_visit_count bigint,
  next_after_population bigint, next_after_city_id uuid,
  default_currency text, entity_type text, timezone_scope text
) language plpgsql stable security definer set search_path = pg_catalog, public, private as $$
declare actor uuid := auth.uid();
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
           (select count(distinct journey.id)
              from public.personal_visit_journeys journey
              join public.personal_visit_destinations destination
                on destination.journey_id = journey.id
             where journey.owner_id = actor
               and destination.visit_kind = 'visited'
               and destination.city_id_snapshot = core.city_id)::bigint,
           core.next_after_population, core.next_after_city_id,
           curated.default_currency, curated.entity_type, curated.timezone_scope
      from private.browse_city_catalog_core(
        upper(btrim(p_country_iso2)), p_query,
        p_after_population, p_after_city_id, p_limit
      ) core
      join public.curated_destination_catalog curated on curated.city_id = core.city_id;
end;
$$;
alter function public.browse_curated_destinations(text,text,bigint,uuid,integer) owner to postgres;
revoke all on function public.browse_curated_destinations(text,text,bigint,uuid,integer)
  from public, anon, service_role;
grant execute on function public.browse_curated_destinations(text,text,bigint,uuid,integer)
  to authenticated;

create function public.list_curated_destination_countries()
returns table (iso2 text, name_en text, default_currency text)
language plpgsql stable security definer set search_path = pg_catalog, public as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  return query
    select country.iso2, country.name_en, country.default_currency
      from public.curated_country_catalog country
     order by country.name_en, country.iso2;
end;
$$;
alter function public.list_curated_destination_countries() owner to postgres;
revoke all on function public.list_curated_destination_countries()
  from public, anon, service_role;
grant execute on function public.list_curated_destination_countries() to authenticated;

commit;
