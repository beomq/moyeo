import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { GlobalTripFixture, readLocalSupabaseStatus } from "../tests/integration/global_trip_test_support";

type HttpProof = {
	readonly name: string;
	readonly url: string;
	readonly payload: unknown;
	readonly status: number;
	readonly contentRange: string | null;
	readonly body: unknown;
};

if (!Bun.argv.includes("--local-only")) throw new TypeError("local_only_required");
const outputIndex = Bun.argv.indexOf("--evidence-dir");
const outputDirectory = resolve(Bun.argv[outputIndex + 1] ?? ".omo/evidence/global-trip-backend");
if (outputIndex < 0) throw new TypeError("evidence_directory_required");
const status = readLocalSupabaseStatus();
const fixture = new GlobalTripFixture();
const requests: HttpProof[] = [];
let cleanupFailures: number | null = null;

try {
	await fixture.initialize();
	const session = await fixture.ready().owner.client.auth.getSession();
	const token = session.data.session?.access_token;
	if (!token) throw new TypeError("catalog_session_missing");

	async function request(
		name: string,
		path: string,
		expectedStatus: number,
		payload?: object,
		authenticated = true,
	): Promise<HttpProof> {
		const url = new URL(`/rest/v1/${path}`, status.apiUrl).href;
		const response = await fetch(url, {
			method: payload === undefined ? "GET" : "POST",
			headers: {
				apikey: status.anonKey,
				...(authenticated ? { Authorization: `Bearer ${token}` } : {}),
				"Content-Type": "application/json",
				Prefer: "count=exact",
			},
			...(payload === undefined ? {} : { body: JSON.stringify(payload) }),
			signal: AbortSignal.timeout(30_000),
		});
		const proof = {
			name, url, payload: payload ?? null, status: response.status,
			contentRange: response.headers.get("content-range"), body: await response.json(),
		};
		requests.push(proof);
		if (response.status !== expectedStatus) throw new TypeError(`${name}:status_${response.status}`);
		return proof;
	}

	const countries = await request("country-count", "country_catalog?select=iso2&limit=1", 206);
	const cities = await request("city-count", "city_catalog?select=city_id&limit=1", 206);
	const countryCount = Number(countries.contentRange?.split("/")[1]);
	const cityCount = Number(cities.contentRange?.split("/")[1]);
	if (!(countryCount >= 240 && cityCount >= 100_000)) throw new TypeError("catalog_coverage_failed");

	for (const [country, query] of [
		["CH", "Zurich"], ["US", "New York"], ["PE", "Lima"],
		["JP", "Tokyo"], ["ZA", "Cape Town"], ["AU", "Sydney"],
	]) {
		const proof = await request(`browse-${country}`, "rpc/browse_destination_cities", 200, {
			p_country_iso2: country, p_query: query, p_limit: 5,
		});
		if (!Array.isArray(proof.body) || proof.body.length === 0 ||
			proof.body.some((row) => row.country_iso2 !== country || !row.city_id || !row.timezone)) {
			throw new TypeError(`catalog_browse_failed:${country}`);
		}
	}
	await request("anonymous-denied", "country_catalog?select=iso2&limit=1", 401, undefined, false);
	await request("malformed-limit", "rpc/browse_destination_cities", 400, {
		p_country_iso2: "CH", p_limit: 51,
	});
	console.log(JSON.stringify({ countryCount, cityCount, httpChecks: requests.length }));
} finally {
	cleanupFailures = await fixture.cleanup();
	await mkdir(outputDirectory, { recursive: true });
	await writeFile(resolve(outputDirectory, "catalog-http-proof.json"),
		JSON.stringify({ requests, cleanupFailures }, null, 2));
	if (cleanupFailures !== 0) throw new TypeError(`catalog_cleanup_failed:${cleanupFailures}`);
}
