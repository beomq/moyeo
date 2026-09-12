import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { once } from "node:events";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import type { AddressInfo } from "node:net";
import { createClient } from "@supabase/supabase-js";
import {
	createGooglePlacesHandler,
	type GooglePlacesSession,
} from "../../functions/google-places/google_places_handler.ts";
import {
	GlobalTripFixture,
	readLocalSupabaseStatus,
	withTimeout,
} from "./global_trip_test_support";

type CapturedGoogleRequest = {
	readonly body: unknown;
	readonly fieldMask: string | undefined;
	readonly apiKey: string | undefined;
};

const googleApiKey = "local-google-fixture-secret";
const signingKey = new TextEncoder().encode(
	"real-http-signing-key-with-at-least-thirty-two-bytes",
);

let edgeUrl = "";
let googleUrl = "";
let fixture = new GlobalTripFixture();
let edgeServer: ReturnType<typeof createServer> | null = null;
let googleServer: ReturnType<typeof createServer> | null = null;
let nativeFetch: typeof globalThis.fetch;
const googleRequests: CapturedGoogleRequest[] = [];

async function requestBody(request: IncomingMessage): Promise<Uint8Array | undefined> {
	const chunks: Uint8Array[] = [];
	for await (const chunk of request) {
		chunks.push(typeof chunk === "string" ? new TextEncoder().encode(chunk) : chunk);
	}
	if (chunks.length === 0) return undefined;
	return Buffer.concat(chunks);
}

async function sendWebResponse(response: Response, outgoing: ServerResponse): Promise<void> {
	outgoing.statusCode = response.status;
	response.headers.forEach((value, name) => outgoing.setHeader(name, value));
	outgoing.end(Buffer.from(await response.arrayBuffer()));
}

async function listenOnOsPort(
	server: ReturnType<typeof createServer>,
	failureCode: string,
): Promise<string> {
	const listening = once(server, "listening");
	server.listen(0, "127.0.0.1");
	await withTimeout(listening, 10_000, failureCode);
	const address = server.address() as AddressInfo | null;
	if (address === null) throw new TypeError(`${failureCode}:missing_address`);
	return `http://127.0.0.1:${address.port}`;
}

beforeAll(async () => {
	await fixture.initialize();
	const status = readLocalSupabaseStatus();

	googleServer = createServer(async (request, response) => {
		try {
			const rawBody = await requestBody(request);
			googleRequests.push({
				body: rawBody === undefined ? null : JSON.parse(new TextDecoder().decode(rawBody)),
				fieldMask: request.headers["x-goog-fieldmask"],
				apiKey: request.headers["x-goog-api-key"],
			});
			response.writeHead(200, { "content-type": "application/json" });
			response.end(
				JSON.stringify({
					places: [
						{
							id: "ChIJzzlcLQGifDURm_JbQKHsEX4",
							displayName: { text: "Seoul" },
							formattedAddress: "Seoul, South Korea",
							location: { latitude: 37.5665, longitude: 126.978 },
							primaryType: "locality",
							types: ["locality", "political"],
							addressComponents: [
								{ longText: "Seoul", shortText: "Seoul", types: ["locality", "political"] },
								{
									longText: "Seoul",
									shortText: "Seoul",
									types: ["administrative_area_level_1", "political"],
								},
								{ longText: "South Korea", shortText: "KR", types: ["country", "political"] },
							],
						},
					],
				}),
			);
		} catch (error) {
			response.writeHead(500, { "content-type": "application/json" });
			response.end(JSON.stringify({ error: error instanceof Error ? error.name : "fixture_error" }));
		}
	});
	googleUrl = await listenOnOsPort(googleServer, "google_fixture_not_ready");

	nativeFetch = globalThis.fetch;
	globalThis.fetch = ((input: string | URL | Request, init?: RequestInit) => {
		const requested = new URL(
			typeof input === "string" || input instanceof URL ? input.toString() : input.url,
		);
		if (requested.hostname !== "places.googleapis.com") return nativeFetch(input, init);
		const local = new URL(requested.pathname + requested.search, googleUrl);
		return nativeFetch(local, init);
	}) as typeof globalThis.fetch;

	const handler = createGooglePlacesHandler({
		async authenticate(token) {
			const client = createClient(status.apiUrl.href, status.anonKey, {
				auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
				global: { headers: { Authorization: `Bearer ${token}` } },
			});
			const user = await client.auth.getUser();
			if (user.error !== null || user.data.user === null) return null;
			return {
				userId: user.data.user.id,
				async consumeQuota(kind: "search" | "photo") {
					const consumed = await client.rpc("consume_google_places_quota", {
						p_kind: kind,
					});
					if (consumed.error !== null) throw consumed.error;
					return consumed.data === true;
				},
				async resolveSearchContext(context: { readonly tripId: string }) {
					const membership = await client
						.from("trip_members")
						.select("trip_id")
						.eq("trip_id", context.tripId)
						.eq("user_id", user.data.user.id)
						.eq("status", "accepted")
						.maybeSingle();
					if (membership.error !== null) throw membership.error;
					return membership.data === null
						? null
						: { searchContext: context, latitude: null, longitude: null };
				},
			} as GooglePlacesSession;
		},
		async searchGoogle(query, count, options?: unknown) {
			const searchOptions = options as
				| { readonly includedType?: string; readonly locationBias?: unknown }
				| undefined;
			const response = await fetch("https://places.googleapis.com/v1/places:searchText", {
				method: "POST",
				headers: {
					"content-type": "application/json",
					"x-goog-api-key": googleApiKey,
					"x-goog-fieldmask": "places.id,places.displayName,places.formattedAddress,places.location,places.addressComponents",
				},
				body: JSON.stringify({
					textQuery: query,
					maxResultCount: count,
					...(searchOptions?.includedType === undefined
						? {}
						: { includedType: searchOptions.includedType }),
					...(searchOptions?.locationBias === undefined
						? {}
						: { locationBias: searchOptions.locationBias }),
				}),
			});
			const payload = (await response.json()) as {
				readonly places: readonly [{
					readonly id: string;
					readonly displayName: { readonly text: string };
					readonly formattedAddress: string;
					readonly location: { readonly latitude: number; readonly longitude: number };
				}];
			};
			return payload.places.map((place) => ({
				name: place.displayName.text,
				address: place.formattedAddress,
				lat: place.location.latitude,
				lng: place.location.longitude,
				category: "etc" as const,
				coverImage: "https://images.example/city.jpg",
				photoName: null,
				provider: "google_places",
				providerPlaceId: place.id,
				countryIso2: "KR",
				admin1Name: "Seoul",
				cityName: "Seoul",
			}));
		},
		fetchGooglePhoto() {
			throw new TypeError("unexpected_photo_request");
		},
		nowEpochSeconds: () => 2_000_000_000,
		createNonce: () => "00112233445566778899aabbccddeeff",
		signingKey,
	});
	edgeServer = createServer(async (request, response) => {
		try {
			const body = await requestBody(request);
			const webRequest = new Request(
				`${edgeUrl || "http://127.0.0.1"}${request.url ?? "/"}`,
				{
					method: request.method,
					headers: request.headers as Record<string, string>,
					body,
				},
			);
			await sendWebResponse(await handler(webRequest), response);
		} catch (error) {
			response.writeHead(500, { "content-type": "application/json" });
			response.end(JSON.stringify({ error: error instanceof Error ? error.name : "edge_error" }));
		}
	});
	edgeUrl = await listenOnOsPort(edgeServer, "google_edge_not_ready");
}, 60_000);

afterAll(async () => {
	globalThis.fetch = nativeFetch;
	if (edgeServer !== null) {
		const closed = once(edgeServer, "close");
		edgeServer.close();
		await withTimeout(closed, 10_000, "google_edge_close_timeout");
	}
	if (googleServer !== null) {
		const closed = once(googleServer, "close");
		googleServer.close();
		await withTimeout(closed, 10_000, "google_fixture_close_timeout");
	}
	expect(await fixture.cleanup()).toBe(0);
});

describe("Google Places real HTTP additive contract", () => {
	it("sends locality search and returns provider identity without leaking secrets or an invented timezone", async () => {
		// Given
		googleRequests.length = 0;
		const ready = fixture.ready();
		const session = await ready.owner.client.auth.getSession();
		const accessToken = session.data.session?.access_token;
		expect(accessToken).toBeString();

		// When
		const response = await nativeFetch(`${edgeUrl}/?action=search`, {
			method: "POST",
			headers: {
				authorization: `Bearer ${accessToken}`,
				"content-type": "application/json",
			},
			body: JSON.stringify({
				query: "Seoul",
				maxResultCount: 3,
				searchKind: "city",
				context: { tripId: ready.trip.id },
			}),
		});
		const rawBody = await response.text();
		const body: unknown = JSON.parse(rawBody);

		// Then
		expect(response.status).toBe(200);
		expect(googleRequests).toHaveLength(1);
		expect(googleRequests[0]?.body).toEqual(
			expect.objectContaining({
				textQuery: "Seoul",
				maxResultCount: 3,
				includedType: "locality",
			}),
		);
		expect(googleRequests[0]?.body).not.toHaveProperty("locationBias");
		expect(googleRequests[0]?.fieldMask).toContain("places.id");
		expect(googleRequests[0]?.fieldMask).toContain("places.addressComponents");
		expect(googleRequests[0]?.apiKey).toBe(googleApiKey);
		expect(body).toEqual({
			results: [
				expect.objectContaining({
					provider: "google_places",
					providerPlaceId: "ChIJzzlcLQGifDURm_JbQKHsEX4",
					countryIso2: "KR",
					admin1Name: "Seoul",
					cityName: "Seoul",
					searchContext: { tripId: ready.trip.id },
				}),
			],
		});
		expect(rawBody).not.toContain(googleApiKey);
		expect(rawBody).not.toContain("timeZone");
		expect(rawBody).not.toContain("timezone");
	});

	it("maps the faithful Google HTTP payload to stable provider and address identity fields", async () => {
		// Given
		googleRequests.length = 0;
		const adapterUrl = new URL(
			"../../functions/google-places/google_places_google_adapter.ts",
			import.meta.url,
		).href;
		const script = `
			const fixtureUrl = Deno.args[0];
			const adapterUrl = Deno.args[1];
			const nativeFetch = globalThis.fetch;
			globalThis.fetch = (input, init) => {
				const requested = new URL(typeof input === "string" || input instanceof URL ? input.toString() : input.url);
				if (requested.hostname !== "places.googleapis.com") return nativeFetch(input, init);
				return nativeFetch(new URL(requested.pathname + requested.search, fixtureUrl), init);
			};
			const { createGooglePlacesUpstream } = await import(adapterUrl);
			const upstream = createGooglePlacesUpstream("${googleApiKey}");
			const results = await upstream.searchGoogle("Seoul", 3, {
				searchKind: "city",
				includedType: "locality",
			});
			console.log(JSON.stringify(results));
		`;
		const processHandle = Bun.spawn(
			["deno", "eval", script, googleUrl, adapterUrl],
			{ stdout: "pipe", stderr: "pipe" },
		);

		// When
		const exitCode = await withTimeout(
			processHandle.exited,
			30_000,
			"google_adapter_process_timeout",
		);
		const stdout = await new Response(processHandle.stdout).text();
		const stderr = await new Response(processHandle.stderr).text();
		expect(exitCode, stderr).toBe(0);
		const results: unknown = JSON.parse(stdout);

		// Then
		expect(googleRequests).toHaveLength(1);
		expect(results).toEqual([
			expect.objectContaining({
				provider: "google_places",
				providerPlaceId: "ChIJzzlcLQGifDURm_JbQKHsEX4",
				countryIso2: "KR",
				admin1Name: "Seoul",
				cityName: "Seoul",
			}),
		]);
		expect(googleRequests[0]?.body).toEqual(
			expect.objectContaining({ includedType: "locality" }),
		);
		expect(stdout).not.toContain(googleApiKey);
		expect(stdout).not.toContain("timezone");
	});
});
