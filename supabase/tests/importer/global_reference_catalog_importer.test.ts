import { describe, expect, it } from "bun:test";
import {
	CatalogImportError,
	parseAdmin1Codes,
	parseAlternateChunks,
	parseAlternateNames,
	parseCities,
	parseCountryInfo,
	parseManifest,
	selectSupportedCities,
	validateCatalog,
} from "../../scripts/import_global_reference_catalog";

const countries = `# comment\nCH\tCHE\t756\tSZ\tSwitzerland\tBern\t41290\t7581000\tEU\t.ch\tCHF\tSwiss Franc\t41\t####\tCH\tde-CH,fr-CH\t2658434\tIT,AT\nGB\tGBR\t826\tUK\tUnited Kingdom\tLondon\t244820\t62348447\tEU\t.uk\tGBP\tPound Sterling\t44\t@#£\tGB\ten-GB\t2635167\tIE\n`;
const admin1 = `CH.ZH\tZurich\tZurich\t2657895\nGB.ENG\tEngland\tEngland\t6269131\n`;
const cities = `2657896\tZürich\tZurich\tZurich,Zuerich\t47.36667\t8.55\tP\tPPLA\tCH\t\tZH\t\t\t\t341730\t408\t408\tEurope/Zurich\t2025-01-01\n2643743\tLondon\tLondon\t\t51.50853\t-0.12574\tP\tPPLC\tGB\t\tENG\t\t\t\t8961989\t25\t11\tEurope/London\t2025-01-01\n`;

describe("global reference catalog importer parsing", () => {
	it("parses country currencies, admin1, cities, and useful aliases", () => {
		const countryRows = parseCountryInfo(countries);
		const adminRows = parseAdmin1Codes(admin1, new Set(["CH", "GB"]));
		const cityRows = parseCities(cities, countryRows, adminRows, "2026-09-11");
		const aliases = parseAlternateNames(
			`1\t2657896\ten\tZurich\t1\t0\t0\t0\t\t\n2\t2657896\tko\t취리히\t0\t0\t0\t0\t\t\n3\t9999999\ten\tOrphan\t0\t0\t0\t0\t\t\n4\t2657896\tfr\tZurich FR\t0\t0\t0\t0\t\t\n`,
			new Set(cityRows.map((row) => row.sourceCityId)),
		);

		expect(countryRows[0]).toMatchObject({ iso2: "CH", defaultCurrency: "CHF" });
		expect(cityRows[0]).toMatchObject({ name: "Zürich", nameAscii: "Zurich", admin1Name: "Zurich", timezone: "Europe/Zurich" });
		expect(cityRows[0]?.cityId).toBe("719b358c-6de5-5c25-9c38-4741e6fcc77c");
		expect(aliases.map((row) => [row.languageCode, row.alias])).toEqual([["en", "Zurich"], ["ko", "취리히"]]);
	});

	it("rejects malformed, duplicate, unknown timezone, and unknown currency input", () => {
		expect(() => parseCountryInfo(`${countries}CH\tCHE\t756\tSZ\tDuplicate\n`)).toThrow(CatalogImportError);
		expect(() => parseCities("broken", parseCountryInfo(countries), parseAdmin1Codes(admin1, new Set(["CH", "GB"])), "v1")).toThrow(CatalogImportError);
		const parsedCountries = parseCountryInfo(countries);
		const parsedAdmin = parseAdmin1Codes(admin1, new Set(["CH", "GB"]));
		const parsedCities = parseCities(cities.replace("Europe/Zurich", "Mars/Olympus"), parsedCountries, parsedAdmin, "v1");
		expect(() => validateCatalog(parsedCountries, parsedCities, new Set(["Europe/Zurich", "Europe/London"]), new Map([["CHF", 2], ["GBP", 2]]))).toThrow("unknown_timezone");
		expect(() => validateCatalog(parsedCountries, parseCities(cities, parsedCountries, parsedAdmin, "v1"), new Set(["Europe/Zurich", "Europe/London"]), new Map([["GBP", 2]]))).toThrow("unknown_currency");
	});

	it("decodes a Korean alias split inside a UTF-8 character", async () => {
		const encoded = new TextEncoder().encode("1\t2657896\tko\t취리히\t1\t0\t0\t0\t\t\n");
		const character = new TextEncoder().encode("취");
		const characterStart = encoded.findIndex((byte, index) =>
			byte === character[0] && encoded[index + 1] === character[1] && encoded[index + 2] === character[2]
		);
		expect(characterStart).toBeGreaterThan(0);
		const chunks = [encoded.subarray(0, characterStart + 1), encoded.subarray(characterStart + 1)];

		expect(await parseAlternateChunks(chunks, new Set(["2657896"]))).toEqual([
			{ sourceCityId: "2657896", languageCode: "ko", alias: "취리히", normalizedAlias: "취리히", isPreferred: true },
		]);
	});

	it("validates the pinned cities500 manifest structure and source IDs", () => {
		const validManifest = {
			source: "GeoNames",
			license: "CC BY 4.0",
			snapshotDate: "2026-09-11",
			dataset: "cities500",
			minimumCountries: 240,
			minimumCities: 100000,
			files: Object.fromEntries(
				["countryInfo.txt", "admin1CodesASCII.txt", "cities500.zip", "alternateNamesV2.zip"].map((file) => [
					file.replace(/\.(txt|zip)$/, ""),
					{ file, url: `https://download.geonames.org/export/dump/${file}`, sha256: "a".repeat(64) },
				]),
			),
			timezoneExclusions: [{ sourceCityId: "3874997", timezone: "America/Coyhaique" }],
		};
		expect(parseManifest(JSON.stringify(validManifest))).toMatchObject({ dataset: "cities500", minimumCities: 100000 });
		expect(() => parseManifest(JSON.stringify({ ...validManifest, minimumCities: 99999 }))).toThrow("manifest_invalid");
		expect(() => parseManifest(JSON.stringify({ ...validManifest, snapshotDate: "2026-99-99" }))).toThrow("manifest_invalid");
		expect(() => parseManifest(JSON.stringify({ ...validManifest, unexpected: true }))).toThrow("manifest_invalid");
		expect(() => parseManifest(JSON.stringify({ ...validManifest, timezoneExclusions: [null] }))).toThrow("manifest_invalid");
		expect(() => parseManifest(JSON.stringify({ ...validManifest, timezoneExclusions: [{ sourceCityId: "bogus", timezone: "UTC" }] }))).toThrow("manifest_invalid");
		expect(() => parseManifest(JSON.stringify({ ...validManifest, timezoneExclusions: [{ sourceCityId: "3874997", timezone: "America/Coyhaique", note: "broad filter" }] }))).toThrow("manifest_invalid");
		expect(() => parseManifest(JSON.stringify({ ...validManifest, files: { ...validManifest.files, cities500: { ...validManifest.files.cities500, url: "https://example.com/cities500.zip" } } }))).toThrow("manifest_invalid");
		expect(() => parseManifest(JSON.stringify({ ...validManifest, files: { ...validManifest.files, cities500: { ...validManifest.files.cities500, note: "unpinned" } } }))).toThrow("manifest_invalid");
	});

	it("rejects malformed relevant aliases", () => {
		expect(() => parseAlternateNames("1\t2657896\tko\t\t0\t0\t0\t0\t\t\n", new Set(["2657896"]))).toThrow("malformed_alias");
		expect(() => parseAlternateNames("1\tbogus\tko\t이름\t0\t0\t0\t0\t\t\n", new Set(["2657896"]))).toThrow("malformed_alias");
	});

	it("allows only manifest-pinned timezone exclusions and rejects unexpected tzdb drift", () => {
		const countryRows = parseCountryInfo(countries);
		const cityRows = parseCities(cities, countryRows, parseAdmin1Codes(admin1, new Set(["CH", "GB"])), "v1");
		const unsupported = cityRows.map((row) => ({ sourceCityId: row.sourceCityId, timezone: row.timezone }));
		expect(selectSupportedCities(cityRows, new Set<string>(), unsupported)).toEqual({ cities: [], excluded: unsupported });
		expect(() => selectSupportedCities(cityRows, new Set(["Europe/London"]), unsupported)).toThrow("timezone_exclusion_mismatch");
		expect(() => selectSupportedCities(cityRows, new Set<string>(), unsupported.slice(0, 1))).toThrow("unexpected_timezone");
		expect(() => selectSupportedCities(cityRows, new Set<string>(), [...unsupported, unsupported[0]!])).toThrow("manifest_invalid");
	});
});
