begin;

create extension if not exists pg_trgm;
create schema if not exists private;

create table public.currency_catalog (
  code text primary key check (code ~ '^[A-Z]{3}$'),
  exponent smallint not null check (exponent between 0 and 4),
  active boolean not null default true
);

insert into public.currency_catalog (code, exponent) values
  ('AED',2),('AFN',2),('ALL',2),('AMD',2),('ANG',2),('AOA',2),('ARS',2),('AUD',2),('AWG',2),('AZN',2),('BAM',2),('BBD',2),('BDT',2),('BGN',2),('BHD',3),('BIF',0),('BMD',2),('BND',2),('BOB',2),('BRL',2),('BSD',2),('BTN',2),('BWP',2),('BYN',2),('BZD',2),('CAD',2),('CDF',2),('CHF',2),('CLF',4),('CLP',0),('CNY',2),('COP',2),('CRC',2),('CUP',2),('CVE',2),('CZK',2),('DJF',0),('DKK',2),('DOP',2),('DZD',2),('EGP',2),('ERN',2),('ETB',2),('EUR',2),('FJD',2),('FKP',2),('GBP',2),('GEL',2),('GHS',2),('GIP',2),('GMD',2),('GNF',0),('GTQ',2),('GYD',2),('HKD',2),('HNL',2),('HTG',2),('HUF',2),('IDR',2),('ILS',2),('INR',2),('IQD',3),('IRR',2),('ISK',0),('JMD',2),('JOD',3),('JPY',0),('KES',2),('KGS',2),('KHR',2),('KMF',0),('KPW',2),('KRW',0),('KWD',3),('KYD',2),('KZT',2),('LAK',2),('LBP',2),('LKR',2),('LRD',2),('LSL',2),('LYD',3),('MAD',2),('MDL',2),('MGA',2),('MKD',2),('MMK',2),('MNT',2),('MOP',2),('MRU',2),('MUR',2),('MVR',2),('MWK',2),('MXN',2),('MYR',2),('MZN',2),('NAD',2),('NGN',2),('NIO',2),('NOK',2),('NPR',2),('NZD',2),('OMR',3),('PAB',2),('PEN',2),('PGK',2),('PHP',2),('PKR',2),('PLN',2),('PYG',0),('QAR',2),('RON',2),('RSD',2),('RUB',2),('RWF',0),('SAR',2),('SBD',2),('SCR',2),('SDG',2),('SEK',2),('SGD',2),('SHP',2),('SLE',2),('SOS',2),('SRD',2),('SSP',2),('STN',2),('SYP',2),('SZL',2),('THB',2),('TJS',2),('TMT',2),('TND',3),('TOP',2),('TRY',2),('TTD',2),('TWD',2),('TZS',2),('UAH',2),('UGX',0),('USD',2),('UYU',2),('UYW',4),('UZS',2),('VES',2),('VND',0),('VUV',0),('WST',2),('XAF',0),('XCD',2),('XCG',2),('XOF',0),('XPF',0),('YER',2),('ZAR',2),('ZMW',2),('ZWG',2);

create table public.country_catalog (
  iso2 text primary key check (iso2 ~ '^[A-Z]{2}$'),
  name_en text not null check (btrim(name_en) <> ''),
  default_currency text references public.currency_catalog(code)
);

create table public.catalog_versions (
  source text not null,
  version text not null,
  manifest_sha256 text not null check (manifest_sha256 ~ '^[0-9a-f]{64}$'),
  imported_at timestamptz not null default now(),
  country_count integer not null check (country_count >= 0),
  city_count integer not null check (city_count >= 0),
  alias_count integer not null check (alias_count >= 0),
  is_current boolean not null default false,
  primary key (source, version)
);
create unique index catalog_versions_one_current_source
  on public.catalog_versions(source) where is_current;

create table public.city_catalog (
  city_id uuid primary key,
  source text not null check (source in ('geonames','google_verified','manual_verified')),
  source_city_id text not null check (btrim(source_city_id) <> ''),
  country_iso2 text not null references public.country_catalog(iso2),
  admin1_code text,
  admin1_name text,
  name text not null check (btrim(name) <> ''),
  name_ascii text not null check (btrim(name_ascii) <> ''),
  latitude numeric(9,6) not null check (latitude between -90 and 90),
  longitude numeric(9,6) not null check (longitude between -180 and 180),
  timezone text not null check (btrim(timezone) <> ''),
  population bigint not null default 0 check (population >= 0),
  catalog_version text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (source, source_city_id)
);

create function private.validate_iana_timezone()
returns trigger language plpgsql set search_path = pg_catalog, public as $$
begin
  if exists (
    with valid_zones as materialized (
      select name from pg_catalog.pg_timezone_names
    )
    select 1
    from (select distinct timezone from new_city_timezones) requested
    where not exists (select 1 from valid_zones where name = requested.timezone)
  ) then
    raise exception using errcode = '22023', message = 'unknown_timezone';
  end if;
  return null;
end;
$$;
create trigger city_catalog_validate_timezone_insert
after insert on public.city_catalog
referencing new table as new_city_timezones
for each statement execute function private.validate_iana_timezone();
create trigger city_catalog_validate_timezone_update
after update on public.city_catalog
referencing new table as new_city_timezones
for each statement execute function private.validate_iana_timezone();

create table public.city_aliases (
  city_id uuid not null references public.city_catalog(city_id) on delete cascade,
  language_code text not null default 'und' check (language_code ~ '^[a-z]{2,3}(-[A-Za-z0-9]+)*$' or language_code = 'und'),
  alias text not null check (btrim(alias) <> ''),
  normalized_alias text not null check (btrim(normalized_alias) <> ''),
  is_preferred boolean not null default false,
  primary key (city_id, language_code, normalized_alias)
);
create index city_aliases_normalized_trgm on public.city_aliases using gin (normalized_alias gin_trgm_ops);
create index city_catalog_country_browse on public.city_catalog(country_iso2, population desc, city_id);

create table public.destination_identities (
  id uuid primary key default gen_random_uuid(),
  scope text not null check (scope in ('city','country','unresolved')),
  city_id uuid references public.city_catalog(city_id),
  country_iso2 text not null references public.country_catalog(iso2),
  admin1_code text,
  admin1_name text,
  city_name text,
  latitude numeric(9,6) check (latitude between -90 and 90),
  longitude numeric(9,6) check (longitude between -180 and 180),
  timezone text,
  resolution_source text not null check (resolution_source in ('catalog','google_place','manual','legacy')),
  provider_place_id text,
  raw_label text,
  confirmed_by uuid references public.profiles(id) on delete set null,
  confirmed_at timestamptz not null default now(),
  constraint destination_identity_shape check (
    (scope = 'city' and city_id is not null and city_name is not null and latitude is not null and longitude is not null and timezone is not null and resolution_source = 'catalog')
    or (scope = 'country' and city_id is null and admin1_code is null and admin1_name is null and city_name is null and latitude is null and longitude is null and timezone is null and provider_place_id is null and raw_label is null)
    or (scope = 'unresolved' and city_id is null and city_name is null and raw_label is not null and btrim(raw_label) <> '' and latitude is null and longitude is null)
  )
);
create unique index destination_identities_provider_place_unique
  on public.destination_identities(provider_place_id) where provider_place_id is not null;

alter table public.currency_catalog enable row level security;
alter table public.country_catalog enable row level security;
alter table public.catalog_versions enable row level security;
alter table public.city_catalog enable row level security;
alter table public.city_aliases enable row level security;
alter table public.destination_identities enable row level security;

create policy currency_catalog_authenticated_read on public.currency_catalog for select to authenticated using (auth.uid() is not null);
create policy country_catalog_authenticated_read on public.country_catalog for select to authenticated using (auth.uid() is not null);
create policy catalog_versions_authenticated_read on public.catalog_versions for select to authenticated using (auth.uid() is not null);
create policy city_catalog_authenticated_read on public.city_catalog for select to authenticated using (auth.uid() is not null);
create policy city_aliases_authenticated_read on public.city_aliases for select to authenticated using (auth.uid() is not null);

revoke all on public.currency_catalog, public.country_catalog, public.catalog_versions, public.city_catalog, public.city_aliases, public.destination_identities from public, anon, authenticated;
grant select on public.currency_catalog, public.country_catalog, public.catalog_versions, public.city_catalog, public.city_aliases to authenticated;
grant all on public.currency_catalog, public.country_catalog, public.catalog_versions, public.city_catalog, public.city_aliases, public.destination_identities to service_role;

create function private.browse_city_catalog_core(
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
  select c.city_id, c.country_iso2, c.admin1_code, c.admin1_name,
         c.name, c.name_ascii, c.latitude, c.longitude, c.timezone, c.population,
         c.population, c.city_id
  from public.city_catalog c
  where c.country_iso2 = upper(btrim(p_country_iso2))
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
alter function private.browse_city_catalog_core(text,text,bigint,uuid,integer) owner to postgres;
revoke all on function private.browse_city_catalog_core(text,text,bigint,uuid,integer) from public, anon, authenticated;

-- Migration 005 replaces only this wrapper body to source personal_visit_count
-- from count(distinct personal_visit_journeys.id), preserving this exact signature.
create function public.browse_destination_cities(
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
) language plpgsql stable security definer set search_path = pg_catalog, public, private as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if p_country_iso2 is null or btrim(p_country_iso2) !~ '^[A-Za-z]{2}$' then raise exception 'country_iso2_invalid'; end if;
  if p_query is not null and (length(btrim(p_query)) < 1 or length(btrim(p_query)) > 100) then raise exception 'query_invalid'; end if;
  if p_limit is null or p_limit < 1 or p_limit > 50 then raise exception 'limit_invalid'; end if;
  if (p_after_population is null) <> (p_after_city_id is null) or p_after_population < 0 then raise exception 'cursor_invalid'; end if;
  return query
    select core.city_id, core.country_iso2, core.admin1_code, core.admin1_name,
           core.name, core.name_ascii, core.latitude, core.longitude,
           core.timezone, core.population, 0::bigint,
           core.next_after_population, core.next_after_city_id
    from private.browse_city_catalog_core(upper(btrim(p_country_iso2)), p_query, p_after_population, p_after_city_id, p_limit) core;
end;
$$;
alter function public.browse_destination_cities(text,text,bigint,uuid,integer) owner to postgres;
revoke all on function public.browse_destination_cities(text,text,bigint,uuid,integer) from public, anon, service_role;
grant execute on function public.browse_destination_cities(text,text,bigint,uuid,integer) to authenticated;

create function public.confirm_destination_identity(
  p_trip_id uuid,
  p_city_id uuid,
  p_country_iso2 text,
  p_provider_place_id text,
  p_raw_label text,
  p_manual_timezone text,
  p_resolution_source text
) returns uuid language plpgsql volatile security definer set search_path = pg_catalog, public, private as $$
declare
  actor uuid := auth.uid();
  selected public.city_catalog%rowtype;
  existing public.destination_identities%rowtype;
  result_id uuid;
  normalized_country text := upper(btrim(p_country_iso2));
  identity_scope text;
begin
  if actor is null then raise exception 'not_authenticated'; end if;
  if not public.is_trip_member(p_trip_id) then raise exception 'trip_not_found'; end if;
  if p_provider_place_id is not null then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('google:' || p_provider_place_id, 0));
  end if;
  if p_resolution_source = 'catalog' then
    if p_city_id is null then raise exception 'catalog_city_required'; end if;
    select * into selected from public.city_catalog where city_id = p_city_id and country_iso2 = normalized_country;
    if not found then raise exception 'catalog_city_not_found'; end if;
    identity_scope := 'city';
  else
    if p_resolution_source not in ('google_place','manual','legacy') then raise exception 'resolution_source_invalid'; end if;
    if not exists (select 1 from public.country_catalog where iso2 = normalized_country) then raise exception 'country_not_found'; end if;
    if p_manual_timezone is not null and not exists (select 1 from pg_catalog.pg_timezone_names where name = p_manual_timezone) then raise exception 'unknown_timezone'; end if;
    identity_scope := case when nullif(btrim(coalesce(p_raw_label,'')), '') is null and p_provider_place_id is null then 'country' else 'unresolved' end;
    if identity_scope = 'unresolved' and nullif(btrim(coalesce(p_raw_label,'')), '') is null then raise exception 'unresolved_label_required'; end if;
  end if;

  if p_provider_place_id is not null then
    select * into existing
    from public.destination_identities
    where provider_place_id = p_provider_place_id;
    if found then
      if p_resolution_source = 'catalog' then
        if row(existing.scope, existing.city_id, existing.country_iso2,
               existing.admin1_code, existing.admin1_name, existing.city_name,
               existing.latitude, existing.longitude, existing.timezone,
               existing.resolution_source, existing.raw_label)
           is distinct from
           row('city'::text, selected.city_id, selected.country_iso2,
               selected.admin1_code, selected.admin1_name, selected.name,
               selected.latitude, selected.longitude, selected.timezone,
               'catalog'::text, p_raw_label) then
          raise exception 'provider_identity_conflict';
        end if;
      elsif row(existing.scope, existing.city_id, existing.country_iso2,
                existing.admin1_code, existing.admin1_name, existing.city_name,
                existing.latitude, existing.longitude, existing.timezone,
                existing.resolution_source, existing.raw_label)
            is distinct from
            row(identity_scope, null::uuid, normalized_country,
                null::text, null::text, null::text,
                null::numeric, null::numeric, p_manual_timezone,
                p_resolution_source, p_raw_label) then
        raise exception 'provider_identity_conflict';
      end if;
      return existing.id;
    end if;
  end if;

  if p_resolution_source = 'catalog' then
    insert into public.destination_identities(scope,city_id,country_iso2,admin1_code,admin1_name,city_name,latitude,longitude,timezone,resolution_source,provider_place_id,raw_label,confirmed_by)
    values ('city',selected.city_id,selected.country_iso2,selected.admin1_code,selected.admin1_name,selected.name,selected.latitude,selected.longitude,selected.timezone,'catalog',p_provider_place_id,p_raw_label,actor)
    returning id into result_id;
  else
    insert into public.destination_identities(scope,country_iso2,timezone,resolution_source,provider_place_id,raw_label,confirmed_by)
    values (identity_scope,normalized_country,p_manual_timezone,p_resolution_source,p_provider_place_id,p_raw_label,actor)
    returning id into result_id;
  end if;
  return result_id;
end;
$$;
alter function public.confirm_destination_identity(uuid,uuid,text,text,text,text,text) owner to postgres;
revoke all on function public.confirm_destination_identity(uuid,uuid,text,text,text,text,text) from public, anon, service_role;
grant execute on function public.confirm_destination_identity(uuid,uuid,text,text,text,text,text) to authenticated;

revoke all on function private.validate_iana_timezone() from public, anon, authenticated;
grant execute on function private.validate_iana_timezone() to service_role;

commit;
