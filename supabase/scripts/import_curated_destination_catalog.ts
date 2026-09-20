import { createHash } from "node:crypto";
import { mkdir, rm, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import {
	argumentValue,
	CatalogRuntimeError,
	parseImportOptions,
	runDatabasePhases,
	type CommandExecutor,
} from "./curated_catalog_import_runtime";

export class CatalogImportError extends Error {
	override readonly name = "CatalogImportError";
	constructor(readonly code: string, message = code) { super(message); }
}

export type CuratedCountry = { iso2: string; nameEn: string; defaultCurrency: string; minorUnits: number };
export type CuratedDestination = {
	curatedDestinationId: string; countryIso2: string; nameKo: string; nameAscii: string;
	aliasesKo: string[]; entityType: string; identitySource: string; identitySourceId: string;
	latitude: number; longitude: number; timezone: string; timezoneScope: "locality" | "representative_point";
	coordinateTimezoneSemantics: string; defaultCurrency: string; minorUnits: number;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ISO2 = /^[A-Z]{2}$/;
const CURRENCY = /^[A-Z]{3}$/;
const LOCALITY_ENTITY_TYPES = new Set(["city","settlement","administrative_city","historic_town","town","village","tourism_locality","neighborhood"]);
function fail(code: string, detail?: string): never { throw new CatalogImportError(code, detail ? `${code}:${detail}` : code); }

function parseCsv(text: string): string[][] {
	const rows: string[][] = []; let row: string[] = []; let cell = ""; let quoted = false;
	for (let index = 0; index < text.length; index++) {
		const char = text[index]!;
		if (quoted) {
			if (char === '"' && text[index + 1] === '"') { cell += '"'; index++; }
			else if (char === '"') quoted = false;
			else cell += char;
		} else if (char === '"') quoted = true;
		else if (char === ",") { row.push(cell); cell = ""; }
		else if (char === "\n") { row.push(cell.replace(/\r$/, "")); rows.push(row); row = []; cell = ""; }
		else cell += char;
	}
	if (quoted) fail("malformed_csv");
	if (cell !== "" || row.length > 0) { row.push(cell.replace(/\r$/, "")); rows.push(row); }
	return rows.filter((values) => values.some((value) => value !== ""));
}

function records(text: string, expected: readonly string[]): Record<string,string>[] {
	const rows = parseCsv(text); const header = rows.shift();
	if (!header || header.join("\0") !== expected.join("\0")) fail("csv_header_invalid");
	return rows.map((values, index) => {
		if (values.length !== expected.length) fail("csv_row_invalid", String(index + 2));
		return Object.fromEntries(expected.map((key, offset) => [key, values[offset]!])) as Record<string,string>;
	});
}
function required(row: Record<string,string>, key: string, line: number): string { const value = row[key]?.trim(); if (!value) fail("required_value_missing", `${line}:${key}`); return value; }
function integer(value: string, line: number): number { const parsed = Number(value); if (!Number.isSafeInteger(parsed) || parsed < 0 || parsed > 4) fail("minor_units_invalid", String(line)); return parsed; }
function coordinate(value: string, min: number, max: number, line: number): number { const parsed = Number(value); if (!Number.isFinite(parsed) || parsed < min || parsed > max) fail("coordinate_invalid", String(line)); return parsed; }

const COUNTRY_FIELDS = ["code","name","currency","minor_units","source","checked_date","exception_rationale"] as const;
const DESTINATION_FIELDS = ["destination_id","country_code","name_ko","canonical_name","aliases_ko","entity_type","identity_source","identity_source_id","representative_latitude","representative_longitude","iana_timezone","coordinate_timezone_semantics","default_currency","currency_minor_units","geography_sources","currency_source","input_rows","checked_at"] as const;

export function parseCuratedCountries(text: string): CuratedCountry[] {
	const seen = new Set<string>();
	return records(text, COUNTRY_FIELDS).map((row, index) => {
		const line = index + 2, iso2 = required(row,"code",line), defaultCurrency = required(row,"currency",line);
		if (!ISO2.test(iso2)) fail("country_code_invalid", String(line));
		if (!CURRENCY.test(defaultCurrency)) fail("currency_code_invalid", String(line));
		if (seen.has(iso2)) fail("duplicate_country", String(line)); seen.add(iso2);
		return { iso2, nameEn: required(row,"name",line), defaultCurrency, minorUnits: integer(required(row,"minor_units",line),line) };
	});
}

export function parseCuratedDestinations(text: string): CuratedDestination[] {
	const ids = new Set<string>(), sources = new Set<string>();
	return records(text, DESTINATION_FIELDS).map((row, index) => {
		const line=index+2, curatedDestinationId=required(row,"destination_id",line);
		const identitySource=required(row,"identity_source",line), identitySourceId=required(row,"identity_source_id",line);
		if (!UUID.test(curatedDestinationId)) fail("destination_id_invalid", String(line));
		if (ids.has(curatedDestinationId)) fail("duplicate_destination_id",String(line)); ids.add(curatedDestinationId);
		const sourceKey=`${identitySource}\0${identitySourceId}`;
		if (sources.has(sourceKey)) fail("duplicate_source_identity",String(line)); sources.add(sourceKey);
		const countryIso2=required(row,"country_code",line), defaultCurrency=required(row,"default_currency",line);
		if (!ISO2.test(countryIso2)) fail("country_code_invalid",String(line));
		if (!CURRENCY.test(defaultCurrency)) fail("currency_code_invalid",String(line));
		const entityType=required(row,"entity_type",line);
		return {
			curatedDestinationId, countryIso2, nameKo:required(row,"name_ko",line), nameAscii:required(row,"canonical_name",line),
			aliasesKo:required(row,"aliases_ko",line).split("|").map((value)=>value.trim()).filter(Boolean),
			entityType, identitySource, identitySourceId,
			latitude:coordinate(required(row,"representative_latitude",line),-90,90,line),
			longitude:coordinate(required(row,"representative_longitude",line),-180,180,line),
			timezone:required(row,"iana_timezone",line), timezoneScope:LOCALITY_ENTITY_TYPES.has(entityType) ? "locality" : "representative_point",
			coordinateTimezoneSemantics:required(row,"coordinate_timezone_semantics",line),
			defaultCurrency, minorUnits:integer(required(row,"currency_minor_units",line),line),
		};
	});
}

export function validateCuratedCatalog(countries: readonly CuratedCountry[], destinations: readonly CuratedDestination[]): void {
	const byCode = new Map(countries.map((country) => [country.iso2,country]));
	for (const destination of destinations) {
		const country=byCode.get(destination.countryIso2); if (!country) fail("destination_country_missing");
		if (country.defaultCurrency !== destination.defaultCurrency || country.minorUnits !== destination.minorUnits) fail("destination_currency_mismatch");
	}
}
function copyCell(value: string | number): string { return String(value).replaceAll("\\","\\\\").replaceAll("\t","\\t").replaceAll("\n","\\n").replaceAll("\r","\\r"); }
function tsv(rows: readonly (readonly (string|number)[])[]): string { return rows.map((row)=>row.map(copyCell).join("\t")).join("\n")+"\n"; }
function sqlLiteral(value: string): string { return `'${value.replaceAll("'", "''")}'`; }
const execute: CommandExecutor = (command, stdin, environment = {}) => {
	const baseEnvironment=Object.fromEntries(Object.entries(process.env).filter(([key])=>!key.startsWith("PG") && !["CURATED_CATALOG_DB_URL","CURATED_CATALOG_PRODUCTION_DB_URL"].includes(key)));
	const spawned=Bun.spawnSync([...command],{env:{...baseEnvironment,...environment},stdin:stdin===undefined?undefined:Buffer.from(stdin),stdout:"pipe",stderr:"pipe"});
	const stderr=new TextDecoder().decode(spawned.stderr);
	if (spawned.exitCode !== 0) fail("command_failed",stderr.trim());
	return {stdout:spawned.stdout,stderr};
};

export async function runImporter(args=Bun.argv.slice(2)): Promise<Record<string,number|string|boolean>> {
	const options=parseImportOptions(args,process.env);
	const destinationsPath=resolve(argumentValue(args,"--destinations") ?? "supabase/data/curated/destinations-final.csv");
	const countriesPath=resolve(argumentValue(args,"--countries") ?? "supabase/data/curated/country-currencies-final.csv");
	const backupArgument=argumentValue(args,"--backup");
	if (!options.dryRun && !backupArgument) fail("backup_path_required");
	const backupPath=backupArgument ? resolve(backupArgument) : "";
	const clientVersionEvidenceArgument=argumentValue(args,"--client-version-evidence");
	const clientVersionEvidencePath=clientVersionEvidenceArgument ? resolve(clientVersionEvidenceArgument) : undefined;
	const countryText=await Bun.file(countriesPath).text(), destinationText=await Bun.file(destinationsPath).text();
	const countries=parseCuratedCountries(countryText);
	const destinations=parseCuratedDestinations(destinationText);
	validateCuratedCatalog(countries,destinations);
	const sourceHash=createHash("sha256").update(countryText).update(destinationText).digest("hex");
	if (countries.length !== 87 || destinations.length !== 1023) fail("catalog_count_invalid");
	const temp=join(process.env.TMPDIR ?? "/tmp",`curated-catalog-${crypto.randomUUID()}`); await mkdir(temp,{recursive:true});
	try {
		const countryFile=join(temp,"countries.tsv"), destinationFile=join(temp,"destinations.tsv"), aliasFile=join(temp,"aliases.tsv");
		await Promise.all([
			writeFile(countryFile,tsv(countries.map((x)=>[x.iso2,x.nameEn,x.defaultCurrency,x.minorUnits]))),
			writeFile(destinationFile,tsv(destinations.map((x)=>[x.curatedDestinationId,x.countryIso2,x.nameKo,x.nameAscii,x.entityType,x.identitySource,x.identitySourceId,x.latitude,x.longitude,x.timezone,x.timezoneScope,x.coordinateTimezoneSemantics,x.defaultCurrency]))),
			writeFile(aliasFile,tsv(destinations.flatMap((x)=>[x.nameKo,x.nameAscii,...x.aliasesKo].map((alias)=>[x.identitySource,x.identitySourceId,alias,alias.normalize("NFKC").trim().toLocaleLowerCase("und")])))),
		]);
		const stageSql=`create temp table stage_country(iso2 text,name_en text,default_currency text,minor_units smallint) on commit drop;
create temp table stage_destination(curated_destination_id uuid,country_iso2 text,name_ko text,name_ascii text,entity_type text,identity_source text,identity_source_id text,latitude numeric,longitude numeric,timezone text,timezone_scope text,semantics text,default_currency text) on commit drop;
create temp table stage_alias(identity_source text,identity_source_id text,alias text,normalized_alias text) on commit drop;
\\copy stage_country from ${sqlLiteral(countryFile)};
\\copy stage_destination from ${sqlLiteral(destinationFile)};
\\copy stage_alias from ${sqlLiteral(aliasFile)};
do $$ begin
 if (select count(*) from stage_country)<>${countries.length} or (select count(*) from stage_destination)<>${destinations.length} then raise exception 'staging_count_mismatch'; end if;
 if exists(select 1 from stage_country s left join public.currency_catalog c on c.code=s.default_currency where c.code is null) then raise exception 'unknown_currency'; end if;
 if exists(select 1 from stage_country s join public.currency_catalog c on c.code=s.default_currency where c.exponent<>s.minor_units) then raise exception 'currency_exponent_mismatch'; end if;
 if exists(select 1 from stage_destination s left join pg_catalog.pg_timezone_names z on z.name=s.timezone where z.name is null) then raise exception 'unknown_timezone'; end if;
end $$;`;
		const countryValues=countries.map((country)=>`(${sqlLiteral(country.defaultCurrency)},${country.minorUnits})`).join(",");
		const timezoneValues=destinations.map((destination)=>`(${sqlLiteral(destination.timezone)})`).join(",");
		const preflightSql=`begin read only;
do $$ begin
 if not exists(select 1 from supabase_migrations.schema_migrations where version='202609120002') then raise exception 'required_migration_missing'; end if;
 if array_position(array[
  to_regclass('public.currency_catalog'),to_regclass('public.country_catalog'),to_regclass('public.city_catalog'),
  to_regclass('public.city_aliases'),to_regclass('public.catalog_versions'),to_regclass('public.destination_identities'),
  to_regclass('public.curated_country_catalog'),to_regclass('public.curated_destination_catalog')
 ],null) is not null then raise exception 'catalog_schema_missing'; end if;
 if exists(select 1 from (values ${countryValues}) s(code,minor_units) left join public.currency_catalog c using(code) where c.code is null) then raise exception 'unknown_currency'; end if;
 if exists(select 1 from (values ${countryValues}) s(code,minor_units) join public.currency_catalog c using(code) where c.exponent<>s.minor_units) then raise exception 'currency_exponent_mismatch'; end if;
 if exists(select 1 from (values ${timezoneValues}) s(name) left join pg_catalog.pg_timezone_names z using(name) where z.name is null) then raise exception 'unknown_timezone'; end if;
end $$;
commit;`;
		const postconditionSql=`do $$ begin
 if (select count(*) from public.curated_country_catalog)<>${countries.length} then raise exception 'curated_country_count_invalid'; end if;
 if (select count(*) from public.curated_destination_catalog)<>${destinations.length} then raise exception 'curated_destination_count_invalid'; end if;
 if (select count(*) from public.catalog_versions where source='curated' and is_current and version='2026-09-12' and manifest_sha256=${sqlLiteral(sourceHash)} and country_count=${countries.length} and city_count=${destinations.length})<>1 then raise exception 'catalog_version_invalid'; end if;
 if exists(select 1 from public.curated_destination_catalog d left join public.curated_country_catalog c on c.iso2=d.country_iso2 left join public.city_catalog city on city.city_id=d.city_id where c.iso2 is null or city.city_id is null) then raise exception 'orphan_curated_destination'; end if;
 if exists(select 1 from public.curated_country_catalog c left join public.country_catalog country on country.iso2=c.iso2 where country.iso2 is null) then raise exception 'orphan_curated_country'; end if;
 if exists(select 1 from public.city_catalog city left join public.country_catalog country on country.iso2=city.country_iso2 where country.iso2 is null) then raise exception 'orphan_catalog_city'; end if;
 if exists(select 1 from public.city_aliases alias left join public.city_catalog city on city.city_id=alias.city_id where city.city_id is null) then raise exception 'orphan_city_alias'; end if;
end $$;`;
		const importSql=`begin;
${stageSql}
insert into public.country_catalog(iso2,name_en,default_currency) select iso2,name_en,default_currency from stage_country on conflict(iso2) do update set name_en=excluded.name_en,default_currency=excluded.default_currency;
insert into public.curated_country_catalog(iso2,name_en,default_currency) select iso2,name_en,default_currency from stage_country on conflict(iso2) do update set name_en=excluded.name_en,default_currency=excluded.default_currency,updated_at=now();
insert into public.city_catalog(city_id,source,source_city_id,country_iso2,name,name_ascii,latitude,longitude,timezone,population,catalog_version)
 select s.curated_destination_id,'manual_verified',s.identity_source||':'||s.identity_source_id,s.country_iso2,s.name_ascii,s.name_ascii,s.latitude,s.longitude,s.timezone,0,'curated-2026-09-12'
 from stage_destination s left join public.city_catalog g on s.identity_source='geonames' and g.source='geonames' and g.source_city_id=s.identity_source_id and g.country_iso2=s.country_iso2 where g.city_id is null
 on conflict(source,source_city_id) do update set country_iso2=excluded.country_iso2,name=excluded.name,name_ascii=excluded.name_ascii,latitude=excluded.latitude,longitude=excluded.longitude,timezone=excluded.timezone,catalog_version=excluded.catalog_version,updated_at=now();
create temp table stage_resolved on commit drop as select s.*,coalesce(g.city_id,s.curated_destination_id) city_id from stage_destination s left join public.city_catalog g on s.identity_source='geonames' and g.source='geonames' and g.source_city_id=s.identity_source_id and g.country_iso2=s.country_iso2;
delete from public.curated_destination_catalog d where not exists(select 1 from stage_resolved s where s.identity_source=d.identity_source and s.identity_source_id=d.identity_source_id);
insert into public.curated_destination_catalog(city_id,curated_destination_id,country_iso2,name_ko,name_ascii,entity_type,identity_source,identity_source_id,default_currency,timezone_scope,coordinate_timezone_semantics)
 select city_id,curated_destination_id,country_iso2,name_ko,name_ascii,entity_type,identity_source,identity_source_id,default_currency,timezone_scope,semantics from stage_resolved
 on conflict(city_id) do update set curated_destination_id=excluded.curated_destination_id,country_iso2=excluded.country_iso2,name_ko=excluded.name_ko,name_ascii=excluded.name_ascii,entity_type=excluded.entity_type,identity_source=excluded.identity_source,identity_source_id=excluded.identity_source_id,default_currency=excluded.default_currency,timezone_scope=excluded.timezone_scope,coordinate_timezone_semantics=excluded.coordinate_timezone_semantics,updated_at=now();
delete from public.city_aliases a using stage_resolved r,public.city_catalog c where a.city_id=r.city_id and c.city_id=r.city_id and c.source<>'geonames';
insert into public.city_aliases(city_id,language_code,alias,normalized_alias,is_preferred)
 select distinct r.city_id,case when a.alias=r.name_ko then 'ko' else 'und' end,a.alias,a.normalized_alias,a.alias in(r.name_ko,r.name_ascii) from stage_alias a join stage_resolved r using(identity_source,identity_source_id)
 on conflict(city_id,language_code,normalized_alias) do update set alias=excluded.alias,is_preferred=excluded.is_preferred;
delete from public.curated_country_catalog c where not exists(select 1 from stage_country s where s.iso2=c.iso2);
delete from public.city_catalog c where not exists(select 1 from public.curated_destination_catalog d where d.city_id=c.city_id) and not exists(select 1 from public.destination_identities d where d.city_id=c.city_id) and not exists(select 1 from public.personal_visit_destinations h where h.city_id_snapshot=c.city_id);
update public.catalog_versions set is_current=false where source='curated' and is_current;
insert into public.catalog_versions(source,version,manifest_sha256,country_count,city_count,alias_count,is_current) values('curated','2026-09-12',${sqlLiteral(sourceHash)},${countries.length},${destinations.length},(select count(*) from public.city_aliases a join public.curated_destination_catalog d using(city_id)),true) on conflict(source,version) do update set manifest_sha256=excluded.manifest_sha256,imported_at=now(),country_count=excluded.country_count,city_count=excluded.city_count,alias_count=excluded.alias_count,is_current=true;
${postconditionSql}
commit;`;
		const verificationSql=`begin read only;
${postconditionSql}
commit;`;
		await runDatabasePhases({...options,backupPath,clientVersionEvidencePath,execute,preflightSql,importSql,verificationSql});
		return {mode:options.mode,dryRun:options.dryRun,countries:countries.length,destinations:destinations.length,sourceHash};
	} finally { await rm(temp,{recursive:true,force:true}); }
}

if (import.meta.main) runImporter().then((result)=>console.log(JSON.stringify(result))).catch((error)=>{console.error(error instanceof CatalogImportError || error instanceof CatalogRuntimeError ? error.message : error); process.exitCode=1;});
