import { uuidV5 } from "./import_global_reference_catalog";

// Minimal prior catalog, not a bulk GeoNames import. Coordinates and zones
// come from destinations-final.csv; the legacy importer owns the live UUIDs.
const cities = `values
	('${uuidV5("geonames:2657896")}'::uuid,'2657896','CH','Zürich','Zurich',47.36667,8.55,'Europe/Zurich'),
	('${uuidV5("geonames:3173435")}'::uuid,'3173435','IT','Milano','Milano',45.46427,9.18951,'Europe/Rome'),
	('${uuidV5("geonames:2643743")}'::uuid,'2643743','GB','London','London',51.50853,-0.12574,'Europe/London')`;

// Only inside the owned empty-stack seed transaction. No upsert on stale data.
export const seedItineraryCatalog = `
	insert into public.country_catalog(iso2,name_en,default_currency) values
		('CH','Switzerland','CHF'),('IT','Italy','EUR'),('GB','United Kingdom','GBP');
	with seeded as (
		insert into public.city_catalog(city_id,source_city_id,country_iso2,name,name_ascii,
			latitude,longitude,timezone,source,catalog_version)
		select prior.*, 'geonames','qa-itinerary' from (${cities}) prior
		returning city_id,name,name_ascii
	)
	insert into public.city_aliases(city_id,alias,normalized_alias,is_preferred)
	select distinct city_id,label,lower(label),label=name
	from seeded cross join lateral (values (name),(name_ascii)) aliases(label);
`;

// Fail prepare rather than handing out a lane with silently replaced identities.
export const itineraryCatalogIntact = `(
	select count(*)=3
	from (${cities}) prior(id,code,iso,label,ascii_name,lat,lon,zone)
	join public.city_catalog c on c.city_id=prior.id and c.country_iso2=prior.iso
		and c.source='geonames' and c.source_city_id=prior.code and c.name=prior.label
		and c.name_ascii=prior.ascii_name and c.timezone=prior.zone
	join public.curated_destination_catalog d on d.city_id=c.city_id and d.country_iso2=c.country_iso2
		and d.identity_source=c.source and d.identity_source_id=c.source_city_id
	join public.city_aliases a on a.city_id=c.city_id and a.language_code='und'
		and a.normalized_alias=lower(prior.ascii_name)
)`;
