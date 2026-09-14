import { describe, expect, it } from "bun:test";
import {
	CatalogImportError,
	parseCuratedCountries,
	parseCuratedDestinations,
	validateCuratedCatalog,
} from "../../scripts/import_curated_destination_catalog";

const countries = `code,name,currency,minor_units,source,checked_date,exception_rationale\nBG,Bulgaria,EUR,2,https://example.invalid,2026-09-12,\nPA,Panama,USD,2,https://example.invalid,2026-09-12,policy\n`;
const destinations = `destination_id,country_code,name_ko,canonical_name,aliases_ko,entity_type,identity_source,identity_source_id,representative_latitude,representative_longitude,iana_timezone,coordinate_timezone_semantics,default_currency,currency_minor_units,geography_sources,currency_source,input_rows,checked_at\n00000000-0000-5000-8000-000000000001,BG,소피아,Sofia,소피아,city,geonames,727011,42.69751,23.32415,Europe/Sofia,GeoNames settlement point,EUR,2,https://example.invalid,https://example.invalid,1,2026-09-12\n00000000-0000-5000-8000-000000000002,PA,파나마 운하,Panama Canal,파나마 운하,attraction_or_protected_area,wikidata,Q7350,9.08,-79.68,America/Panama,representative_point_only,USD,2,https://example.invalid,https://example.invalid,2,2026-09-12\n`;

describe("curated destination catalog importer", () => {
	it("parses Korean display names and representative-point metadata", () => {
		const parsed = parseCuratedDestinations(destinations);
		expect(parsed).toHaveLength(2);
		expect(parsed[0]).toMatchObject({
			nameKo: "소피아", nameAscii: "Sofia", entityType: "city",
			identitySource: "geonames", identitySourceId: "727011",
			timezoneScope: "locality",
		});
		expect(parsed[1]?.timezoneScope).toBe("representative_point");
	});

	it("accepts the explicit Bulgaria EUR and Panama USD policy", () => {
		const parsedCountries = parseCuratedCountries(countries);
		const parsedDestinations = parseCuratedDestinations(destinations);
		expect(() => validateCuratedCatalog(parsedCountries, parsedDestinations)).not.toThrow();
		expect(parsedCountries.map(({ iso2, defaultCurrency }) => [iso2, defaultCurrency]))
			.toEqual([["BG", "EUR"], ["PA", "USD"]]);
	});

	it("rejects a destination currency that differs from its country policy", () => {
		const malformed = destinations.replace(",EUR,2,", ",BGN,2,");
		expect(() => validateCuratedCatalog(
			parseCuratedCountries(countries), parseCuratedDestinations(malformed),
		)).toThrow(new CatalogImportError("destination_currency_mismatch"));
	});

	it("rejects duplicate source identities", () => {
		const duplicate = `${destinations}${destinations.trim().split("\n")[1]!.replace("00000000-0000-5000-8000-000000000001", "00000000-0000-5000-8000-000000000003")}\n`;
		expect(() => parseCuratedDestinations(duplicate))
			.toThrow(/duplicate_source_identity/);
	});
});
