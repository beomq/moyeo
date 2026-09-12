import { createHash, randomUUID } from "node:crypto";
import { mkdir, rm, writeFile } from "node:fs/promises";
import { basename, join, resolve } from "node:path";

export class CatalogImportError extends Error {
	override readonly name = "CatalogImportError";
	constructor(readonly code: string, message = code) { super(message); }
}

export type CountryRow = { iso2: string; nameEn: string; defaultCurrency: string | null };
export type Admin1Row = { code: string; countryIso2: string; name: string; nameAscii: string };
export type CityRow = { cityId: string; sourceCityId: string; countryIso2: string; admin1Code: string | null; admin1Name: string | null; name: string; nameAscii: string; latitude: number; longitude: number; timezone: string; population: number; catalogVersion: string; alternateNames: string[] };
export type AliasRow = { sourceCityId: string; languageCode: string; alias: string; normalizedAlias: string; isPreferred: boolean };
export type TimezoneExclusion = { sourceCityId: string; timezone: string };

type ManifestFile = { file: string; url: string; sha256: string };
type ManifestFileKey = "countryInfo" | "admin1CodesASCII" | "cities500" | "alternateNamesV2";
export type Manifest = { source: "GeoNames"; license: "CC BY 4.0"; snapshotDate: string; dataset: "cities500"; minimumCountries: number; minimumCities: number; timezoneExclusions: TimezoneExclusion[]; files: Record<ManifestFileKey, ManifestFile> };

const UUID_NAMESPACE = "6ba7b810-9dad-11d1-80b4-00c04fd430c8";
const ISO2 = /^[A-Z]{2}$/;
const CURRENCY = /^[A-Z]{3}$/;
const USEFUL_LANGUAGES = new Set(["", "en", "ko", "und"]);

function sourceLines(text: string): string[] { return text.split(/\r?\n/).filter((line) => line.length > 0 && !line.startsWith("#")); }
function fail(code: string, line?: number): never { throw new CatalogImportError(code, line === undefined ? code : `${code}:line_${line}`); }
function required(value: string | undefined, code: string, line: number): string { if (value === undefined || value.trim() === "") fail(code, line); return value; }
function finiteNumber(value: string | undefined, code: string, line: number): number { const parsed = Number(value); if (value === undefined || value.trim() === "" || !Number.isFinite(parsed)) fail(code, line); return parsed; }
function integer(value: string | undefined, code: string, line: number): number { const parsed = finiteNumber(value, code, line); if (!Number.isSafeInteger(parsed)) fail(code, line); return parsed; }

export function normalizeAlias(value: string): string { return value.normalize("NFKC").trim().replace(/\s+/g, " ").toLocaleLowerCase("und"); }

export function uuidV5(name: string, namespace = UUID_NAMESPACE): string {
	const namespaceBytes = Buffer.from(namespace.replaceAll("-", ""), "hex");
	const hash = createHash("sha1").update(namespaceBytes).update(Buffer.from(name, "utf8")).digest();
	hash[6] = (hash[6]! & 0x0f) | 0x50;
	hash[8] = (hash[8]! & 0x3f) | 0x80;
	const hex = hash.subarray(0, 16).toString("hex");
	return `${hex.slice(0,8)}-${hex.slice(8,12)}-${hex.slice(12,16)}-${hex.slice(16,20)}-${hex.slice(20)}`;
}

export function parseCountryInfo(text: string): CountryRow[] {
	const seen = new Set<string>();
	return sourceLines(text).map((line, index) => {
		const fields = line.split("\t"); const lineNumber = index + 1;
		if (fields.length < 17) fail("malformed_country", lineNumber);
		const iso2 = required(fields[0], "malformed_country", lineNumber);
		const nameEn = required(fields[4], "malformed_country", lineNumber);
		const currency = fields[10]?.trim() || null;
		if (!ISO2.test(iso2) || (currency !== null && !CURRENCY.test(currency))) fail("malformed_country", lineNumber);
		if (seen.has(iso2)) fail("duplicate_country", lineNumber); seen.add(iso2);
		return { iso2, nameEn, defaultCurrency: currency };
	});
}

export function parseAdmin1Codes(text: string, countries: ReadonlySet<string>): Map<string, Admin1Row> {
	const rows = new Map<string, Admin1Row>();
	for (const [index, line] of sourceLines(text).entries()) {
		const fields = line.split("\t"); const lineNumber = index + 1;
		if (fields.length < 4) fail("malformed_admin1", lineNumber);
		const code = required(fields[0], "malformed_admin1", lineNumber); const countryIso2 = code.split(".")[0]!;
		if (!countries.has(countryIso2) || rows.has(code)) fail(rows.has(code) ? "duplicate_admin1" : "unknown_admin1_country", lineNumber);
		rows.set(code, { code, countryIso2, name: required(fields[1], "malformed_admin1", lineNumber), nameAscii: required(fields[2], "malformed_admin1", lineNumber) });
	}
	return rows;
}

export function parseCities(text: string, countries: readonly CountryRow[], admin1: ReadonlyMap<string, Admin1Row>, version: string): CityRow[] {
	const countryCodes = new Set(countries.map((row) => row.iso2)); const seen = new Set<string>(); const rows: CityRow[] = [];
	for (const [index, line] of sourceLines(text).entries()) {
		const fields = line.split("\t"); const lineNumber = index + 1;
		if (fields.length !== 19) fail("malformed_city", lineNumber);
		const sourceCityId = required(fields[0], "malformed_city", lineNumber); if (!/^\d+$/.test(sourceCityId)) fail("malformed_city", lineNumber);
		if (seen.has(sourceCityId)) fail("duplicate_city", lineNumber); seen.add(sourceCityId);
		const countryIso2 = required(fields[8], "malformed_city", lineNumber); if (!countryCodes.has(countryIso2)) fail("unknown_city_country", lineNumber);
		const admin1Code = fields[10]?.trim() || null;
		if (admin1Code !== null && (admin1Code.length > 20 || /\s/.test(admin1Code))) fail("malformed_city_admin1", lineNumber);
		// GeoNames documents code 00 as a general area and occasionally publishes
		// city codes before the independently generated admin1 name file catches up.
		// Preserve the validated source code and leave its optional display name null.
		const admin = admin1Code === null ? undefined : admin1.get(`${countryIso2}.${admin1Code}`);
		const latitude = finiteNumber(fields[4], "malformed_city", lineNumber); const longitude = finiteNumber(fields[5], "malformed_city", lineNumber); const population = integer(fields[14], "malformed_city", lineNumber);
		if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180 || population < 0) fail("malformed_city", lineNumber);
		rows.push({ cityId: uuidV5(`geonames:${sourceCityId}`), sourceCityId, countryIso2, admin1Code, admin1Name: admin?.name ?? null, name: required(fields[1], "malformed_city", lineNumber), nameAscii: required(fields[2], "malformed_city", lineNumber), latitude, longitude, timezone: required(fields[17], "malformed_city", lineNumber), population, catalogVersion: version, alternateNames: (fields[3] ?? "").split(",").map((value) => value.trim()).filter(Boolean) });
	}
	return rows;
}

function parseAlternateLine(line: string, lineNumber: number, importedIds: ReadonlySet<string>): AliasRow | null {
	const fields = line.split("\t"); if (fields.length < 4 || fields.length > 10) fail("malformed_alias", lineNumber);
	const sourceCityId = required(fields[1], "malformed_alias", lineNumber); const language = fields[2] ?? "";
	if (!/^\d+$/.test(sourceCityId)) fail("malformed_alias", lineNumber);
	// GeoNames contains blank names in languages we do not ingest. They are not
	// catalog input; imported en/ko/und rows remain strictly nonblank.
	if (!importedIds.has(sourceCityId) || !USEFUL_LANGUAGES.has(language)) return null;
	const alias = required(fields[3], "malformed_alias", lineNumber);
	return { sourceCityId, languageCode: language === "" ? "und" : language, alias, normalizedAlias: normalizeAlias(alias), isPreferred: fields[4] === "1" };
}

export function parseAlternateNames(text: string, importedIds: ReadonlySet<string>): AliasRow[] {
	const result = new Map<string, AliasRow>();
	for (const [index, line] of sourceLines(text).entries()) { const row = parseAlternateLine(line, index + 1, importedIds); if (row === null) continue; const key = `${row.sourceCityId}\0${row.languageCode}\0${row.normalizedAlias}`; const previous = result.get(key); result.set(key, previous === undefined ? row : { ...previous, isPreferred: previous.isPreferred || row.isPreferred }); }
	return [...result.values()];
}

export function validateCatalog(countries: readonly CountryRow[], cities: readonly CityRow[], timezoneNames: ReadonlySet<string>, currencies: ReadonlyMap<string, number>): void {
	for (const country of countries) if (country.defaultCurrency !== null && !currencies.has(country.defaultCurrency)) fail("unknown_currency");
	for (const city of cities) if (!timezoneNames.has(city.timezone)) fail("unknown_timezone");
}

export function selectSupportedCities(cities: readonly CityRow[], timezoneNames: ReadonlySet<string>, expectedExclusions: readonly TimezoneExclusion[]): { cities: CityRow[]; excluded: TimezoneExclusion[] } {
	const expected = new Map(expectedExclusions.map((row) => [`${row.sourceCityId}\0${row.timezone}`, row]));
	if (expected.size !== expectedExclusions.length) fail("manifest_invalid");
	const supported: CityRow[] = [];
	const excluded: TimezoneExclusion[] = [];
	for (const city of cities) {
		const key = `${city.sourceCityId}\0${city.timezone}`;
		if (timezoneNames.has(city.timezone)) {
			if (expected.has(key)) fail("timezone_exclusion_mismatch");
			supported.push(city);
		} else {
			if (!expected.has(key)) fail("unexpected_timezone");
			excluded.push({ sourceCityId: city.sourceCityId, timezone: city.timezone });
		}
	}
	if (excluded.length !== expected.size) fail("timezone_exclusion_mismatch");
	return { cities: supported, excluded };
}

function hasExactKeys(value: object, keys: readonly string[]): boolean { return Object.keys(value).sort().join("\0") === [...keys].sort().join("\0"); }

export function parseManifest(text: string): Manifest {
	let value: unknown; try { value = JSON.parse(text); } catch { fail("manifest_invalid"); }
	const manifestKeys = ["source","license","snapshotDate","dataset","minimumCountries","minimumCities","files","timezoneExclusions"];
	if (typeof value !== "object" || value === null || Array.isArray(value) || !hasExactKeys(value, manifestKeys)) fail("manifest_invalid");
	const manifest = value as Partial<Manifest>;
	const snapshotDate = typeof manifest.snapshotDate === "string" ? new Date(`${manifest.snapshotDate}T00:00:00Z`) : null;
	if (manifest.source !== "GeoNames" || manifest.license !== "CC BY 4.0" || manifest.dataset !== "cities500" || snapshotDate === null || Number.isNaN(snapshotDate.valueOf()) || snapshotDate.toISOString().slice(0, 10) !== manifest.snapshotDate || !Number.isInteger(manifest.minimumCountries) || manifest.minimumCountries! < 240 || !Number.isInteger(manifest.minimumCities) || manifest.minimumCities! < 100000) fail("manifest_invalid");
	const exclusionKeys = new Set<string>();
	if (!Array.isArray(manifest.timezoneExclusions) || manifest.timezoneExclusions.some((row: unknown) => {
		if (typeof row !== "object" || row === null || Array.isArray(row) || !hasExactKeys(row, ["sourceCityId","timezone"])) return true;
		const exclusion = row as Partial<TimezoneExclusion>;
		if (typeof exclusion.sourceCityId !== "string" || !/^[1-9]\d*$/.test(exclusion.sourceCityId) || typeof exclusion.timezone !== "string" || exclusion.timezone !== exclusion.timezone.trim() || exclusion.timezone === "") return true;
		const key = `${exclusion.sourceCityId}\0${exclusion.timezone}`; if (exclusionKeys.has(key)) return true; exclusionKeys.add(key); return false;
	})) fail("manifest_invalid");
	const fileNames: Record<ManifestFileKey, string> = { countryInfo: "countryInfo.txt", admin1CodesASCII: "admin1CodesASCII.txt", cities500: "cities500.zip", alternateNamesV2: "alternateNamesV2.zip" };
	if (typeof manifest.files !== "object" || manifest.files === null || Array.isArray(manifest.files) || !hasExactKeys(manifest.files, Object.keys(fileNames))) fail("manifest_invalid");
	for (const key of Object.keys(fileNames) as ManifestFileKey[]) {
		const file = manifest.files[key]; const expectedFile = fileNames[key];
		if (typeof file !== "object" || file === null || Array.isArray(file) || !hasExactKeys(file, ["file","url","sha256"]) || file.file !== expectedFile || basename(file.file) !== file.file || file.url !== `https://download.geonames.org/export/dump/${expectedFile}` || !/^[0-9a-f]{64}$/.test(file.sha256)) fail("manifest_invalid");
	}
	return manifest as Manifest;
}

async function sha256(path: string): Promise<string> { const hasher = new Bun.CryptoHasher("sha256"); const stream = Bun.file(path).stream().getReader(); while (true) { const chunk = await stream.read(); if (chunk.done) break; hasher.update(chunk.value); } return hasher.digest("hex"); }
async function readDatasetFile(path: string): Promise<string> { if (path.endsWith(".zip")) { const process = Bun.spawnSync(["unzip","-p",path], { stdout: "pipe", stderr: "pipe" }); if (process.exitCode !== 0) fail("archive_invalid"); return new TextDecoder().decode(process.stdout); } return Bun.file(path).text(); }

export async function parseAlternateChunks(chunks: AsyncIterable<Uint8Array> | Iterable<Uint8Array>, importedIds: ReadonlySet<string>): Promise<AliasRow[]> {
	const result = new Map<string, AliasRow>(); const decoder = new TextDecoder("utf-8", { fatal: true }); let remainder = ""; let lineNumber = 0;
	const addLine = (line: string) => {
		lineNumber++; if (line === "" || line.startsWith("#")) return;
		const row = parseAlternateLine(line, lineNumber, importedIds); if (row === null) return;
		const key = `${row.sourceCityId}\0${row.languageCode}\0${row.normalizedAlias}`; const previous = result.get(key);
		result.set(key, previous === undefined ? row : { ...previous, isPreferred: previous.isPreferred || row.isPreferred });
	};
	try {
		for await (const chunk of chunks) { const text = remainder + decoder.decode(chunk, { stream: true }); const lines = text.split(/\r?\n/); remainder = lines.pop() ?? ""; for (const line of lines) addLine(line); }
		remainder += decoder.decode();
	} catch (error) {
		if (error instanceof CatalogImportError) throw error;
		fail("archive_invalid");
	}
	if (remainder !== "") addLine(remainder);
	return [...result.values()];
}

async function parseAlternateArchive(path: string, importedIds: ReadonlySet<string>): Promise<AliasRow[]> {
	if (!path.endsWith(".zip")) return parseAlternateChunks(Bun.file(path).stream(), importedIds);
	const process = Bun.spawn(["unzip","-p",path,"alternateNamesV2.txt"], { stdout: "pipe", stderr: "pipe" });
	const aliases = await parseAlternateChunks(process.stdout, importedIds);
	if (await process.exited !== 0) fail("archive_invalid");
	return aliases;
}

function argumentValue(args: readonly string[], key: string): string | undefined { const exact = args.indexOf(key); const inline = args.find((arg) => arg.startsWith(`${key}=`)); if (exact >= 0) return args[exact + 1]; return inline?.slice(key.length + 1); }
function localDatabaseUrl(): string { const cwd = Bun.env.MOYEO_LOCAL_SUPABASE_WORKDIR || undefined; const status = Bun.spawnSync(["supabase","status","-o","json"], { cwd, stdout: "pipe", stderr: "pipe" }); if (status.exitCode !== 0) fail("local_status_failed"); const decoded = JSON.parse(new TextDecoder().decode(status.stdout)) as Record<string,string>; const raw = decoded.DB_URL ?? decoded.db_url; if (!raw) fail("local_database_url_missing"); const url = new URL(raw); if (!(["127.0.0.1","localhost"] as string[]).includes(url.hostname)) fail("local_database_remote"); return raw; }
function databaseUrl(args: readonly string[]): string { if (args.includes("--local-only")) { if (argumentValue(args,"--project-ref") !== undefined) fail("arguments_invalid"); return localDatabaseUrl(); } const ref = argumentValue(args,"--project-ref"); const confirmation = argumentValue(args,"--confirm-project-ref"); if (!ref || confirmation !== ref) fail("production_confirmation_required"); const url = Bun.env.SUPABASE_DB_URL; if (!url) fail("production_database_url_missing"); return url; }
function copyCell(value: string | number | boolean | null): string { if (value === null) return "\\N"; return String(value).replaceAll("\\","\\\\").replaceAll("\t","\\t").replaceAll("\n","\\n").replaceAll("\r","\\r"); }
function tsv(rows: readonly (readonly (string | number | boolean | null)[])[]): string { return `${rows.map((row) => row.map(copyCell).join("\t")).join("\n")}\n`; }
function sqlLiteral(value: string): string { return `'${value.replaceAll("'", "''")}'`; }

async function queryLines(dbUrl: string, sql: string): Promise<string[]> { const process = Bun.spawnSync(["psql",dbUrl,"--no-psqlrc","--tuples-only","--no-align","--set","ON_ERROR_STOP=1","--command",sql], { stdout:"pipe",stderr:"pipe" }); if (process.exitCode !== 0) fail("database_query_failed"); return new TextDecoder().decode(process.stdout).split(/\r?\n/).filter(Boolean); }

async function applyImport(dbUrl: string, manifest: Manifest, manifestSha: string, countries: readonly CountryRow[], cities: readonly CityRow[], aliases: readonly AliasRow[]): Promise<void> {
	const temp = join(Bun.env.TMPDIR ?? "/tmp", `global-catalog-${randomUUID()}`); await mkdir(temp, { recursive: true });
	const countryPath = join(temp,"countries.tsv"), cityPath = join(temp,"cities.tsv"), aliasPath = join(temp,"aliases.tsv");
	await Promise.all([
		writeFile(countryPath, tsv(countries.map((r) => [r.iso2,r.nameEn,r.defaultCurrency]))),
		writeFile(cityPath, tsv(cities.map((r) => [r.cityId,r.sourceCityId,r.countryIso2,r.admin1Code,r.admin1Name,r.name,r.nameAscii,r.latitude,r.longitude,r.timezone,r.population,r.catalogVersion]))),
		writeFile(aliasPath, tsv(aliases.map((r) => [r.sourceCityId,r.languageCode,r.alias,r.normalizedAlias,r.isPreferred]))),
	]);
	const q = (path: string) => sqlLiteral(path);
	const sql = `begin;
create temp table stage_country (like public.country_catalog including defaults) on commit drop;
create temp table stage_city (city_id uuid,source_city_id text,country_iso2 text,admin1_code text,admin1_name text,name text,name_ascii text,latitude numeric,longitude numeric,timezone text,population bigint,catalog_version text) on commit drop;
create temp table stage_alias (source_city_id text,language_code text,alias text,normalized_alias text,is_preferred boolean) on commit drop;
\\copy stage_country(iso2,name_en,default_currency) from ${q(countryPath)};
\\copy stage_city from ${q(cityPath)};
\\copy stage_alias from ${q(aliasPath)};
analyze stage_country;
analyze stage_city;
analyze stage_alias;
do $$ begin
 if (select count(*) from stage_country) < ${manifest.minimumCountries} then raise exception 'country_count_below_gate'; end if;
 if (select count(*) from stage_city) < ${manifest.minimumCities} then raise exception 'city_count_below_gate'; end if;
 if exists(select 1 from stage_country c left join public.currency_catalog x on x.code=c.default_currency where c.default_currency is not null and x.code is null) then raise exception 'unknown_currency'; end if;
 if exists(select 1 from stage_city c left join pg_catalog.pg_timezone_names z on z.name=c.timezone where z.name is null) then raise exception 'unknown_timezone'; end if;
 if exists(select 1 from stage_city c left join stage_country k on k.iso2=c.country_iso2 where k.iso2 is null) then raise exception 'unknown_city_country'; end if;
 if exists(select 1 from stage_alias a left join stage_city c on c.source_city_id=a.source_city_id where c.source_city_id is null) then raise exception 'orphan_alias'; end if;
end $$;
insert into public.country_catalog(iso2,name_en,default_currency) select iso2,name_en,default_currency from stage_country on conflict(iso2) do update set name_en=excluded.name_en,default_currency=excluded.default_currency;
insert into public.city_catalog(city_id,source,source_city_id,country_iso2,admin1_code,admin1_name,name,name_ascii,latitude,longitude,timezone,population,catalog_version)
 select city_id,'geonames',source_city_id,country_iso2,admin1_code,admin1_name,name,name_ascii,latitude,longitude,timezone,population,catalog_version from stage_city
 on conflict(source,source_city_id) do update set country_iso2=excluded.country_iso2,admin1_code=excluded.admin1_code,admin1_name=excluded.admin1_name,name=excluded.name,name_ascii=excluded.name_ascii,latitude=excluded.latitude,longitude=excluded.longitude,timezone=excluded.timezone,population=excluded.population,catalog_version=excluded.catalog_version,updated_at=now();
analyze public.city_catalog;
delete from public.city_aliases a using public.city_catalog c,stage_city s where a.city_id=c.city_id and c.source='geonames' and c.source_city_id=s.source_city_id;
insert into public.city_aliases(city_id,language_code,alias,normalized_alias,is_preferred) select c.city_id,a.language_code,a.alias,a.normalized_alias,a.is_preferred from stage_alias a join public.city_catalog c on c.source='geonames' and c.source_city_id=a.source_city_id on conflict(city_id,language_code,normalized_alias) do update set alias=excluded.alias,is_preferred=excluded.is_preferred;
delete from public.city_catalog c where c.source='geonames' and c.catalog_version<>${sqlLiteral(manifest.snapshotDate)} and not exists(select 1 from stage_city s where s.source_city_id=c.source_city_id) and not exists(select 1 from public.destination_identities d where d.city_id=c.city_id);
update public.catalog_versions set is_current=false where source='geonames' and is_current;
insert into public.catalog_versions(source,version,manifest_sha256,country_count,city_count,alias_count,is_current) values('geonames',${sqlLiteral(manifest.snapshotDate)},${sqlLiteral(manifestSha)},${countries.length},${cities.length},${aliases.length},true) on conflict(source,version) do update set manifest_sha256=excluded.manifest_sha256,imported_at=now(),country_count=excluded.country_count,city_count=excluded.city_count,alias_count=excluded.alias_count,is_current=true;
commit;`;
	try { const process = Bun.spawnSync(["psql",dbUrl,"--no-psqlrc","--set","ON_ERROR_STOP=1"], { stdin: Buffer.from(sql), stdout:"pipe",stderr:"pipe" }); if (process.exitCode !== 0) throw new CatalogImportError("database_import_failed", new TextDecoder().decode(process.stderr).trim()); } finally { await rm(temp,{recursive:true,force:true}); }
}

export async function runImporter(args = Bun.argv.slice(2)): Promise<{ countries: number; cities: number; aliases: number; excludedUnsupportedTimezone: number; version: string }> {
	const inputDirArg = argumentValue(args,"--input-dir"), manifestArg = argumentValue(args,"--manifest"); if (!inputDirArg || !manifestArg) fail("arguments_invalid");
	const inputDir = resolve(inputDirArg), manifestPath = resolve(manifestArg); const manifestText = await Bun.file(manifestPath).text(); const manifest = parseManifest(manifestText); const manifestSha = createHash("sha256").update(manifestText).digest("hex");
	for (const file of Object.values(manifest.files)) { const path = join(inputDir,file.file); if (await sha256(path) !== file.sha256) fail(`checksum_mismatch_${file.file}`); }
	const dbUrl = databaseUrl(args); const timezoneNames = new Set(await queryLines(dbUrl,"select name from pg_catalog.pg_timezone_names")); const currencyRows = await queryLines(dbUrl,"select code||':'||exponent from public.currency_catalog"); const currencies = new Map(currencyRows.map((line) => { const [code, exponent]=line.split(":"); return [code!,Number(exponent)] as const; }));
	const countries = parseCountryInfo(await readDatasetFile(join(inputDir,manifest.files.countryInfo.file)));
	for (const country of countries) if (country.defaultCurrency !== null && !currencies.has(country.defaultCurrency)) fail("unknown_currency");
	const countryCodes = new Set(countries.map((r) => r.iso2)); const admin = parseAdmin1Codes(await readDatasetFile(join(inputDir,manifest.files.admin1CodesASCII.file)),countryCodes);
	const sourceCities = parseCities(await readDatasetFile(join(inputDir,manifest.files.cities500.file)),countries,admin,manifest.snapshotDate);
	const supported = selectSupportedCities(sourceCities, timezoneNames, manifest.timezoneExclusions);
	const cities = supported.cities; const excludedUnsupportedTimezone = supported.excluded.length;
	const ids = new Set(cities.map((r) => r.sourceCityId));
	const externalAliases = await parseAlternateArchive(join(inputDir,manifest.files.alternateNamesV2.file),ids); const aliasMap = new Map<string,AliasRow>();
	const addAlias = (row: AliasRow) => { const key=`${row.sourceCityId}\0${row.languageCode}\0${row.normalizedAlias}`; const old=aliasMap.get(key); aliasMap.set(key,old===undefined?row:{...old,isPreferred:old.isPreferred||row.isPreferred}); };
	for (const city of cities) { for (const alias of [city.name,city.nameAscii,...city.alternateNames]) addAlias({sourceCityId:city.sourceCityId,languageCode:"und",alias,normalizedAlias:normalizeAlias(alias),isPreferred:alias===city.name}); }
	for (const alias of externalAliases) addAlias(alias); const aliases=[...aliasMap.values()]; validateCatalog(countries,cities,timezoneNames,currencies);
	await applyImport(dbUrl,manifest,manifestSha,countries,cities,aliases); return {countries:countries.length,cities:cities.length,aliases:aliases.length,excludedUnsupportedTimezone,version:manifest.snapshotDate};
}

if (import.meta.main) { runImporter().then((report) => console.log(JSON.stringify(report))).catch((error) => { console.error(error instanceof CatalogImportError ? `${error.code}: ${error.message}` : "unexpected_import_failure"); process.exitCode=1; }); }
