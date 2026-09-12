import { describe, expect, it } from "bun:test";
import {
	createGooglePlacesHandler,
	type GooglePlacesDependencies,
	type GooglePlacesSession,
} from "../functions/google-places/google_places_handler.ts";

const authorization = "Bearer locally-valid-token";
const userId = "00000000-0000-4000-8000-000000000021";
const photoName = "places/ChIJ_test/photos/photo_ref";
const signingKey = new TextEncoder().encode(
	"test-signing-key-with-at-least-thirty-two-bytes",
);

type ResolvedSearchContext = {
	readonly searchContext: {
		readonly tripId: string;
		readonly stopId?: string;
		readonly cityId?: string;
	};
	readonly latitude: number | null;
	readonly longitude: number | null;
};

type Fixture = {
	readonly handler: (request: Request) => Promise<Response>;
	readonly contextCalls: unknown[];
	readonly googleCalls: string[];
	readonly googleOptions: unknown[];
	readonly quotaCalls: string[];
	readonly setNow: (now: number) => void;
};

function fixture(options: {
	readonly authenticated?: boolean;
	readonly quotaAllowed?: boolean;
	readonly now?: number;
	readonly resolvedContext?: ResolvedSearchContext | null;
} = {}): Fixture {
	const contextCalls: unknown[] = [];
	const googleCalls: string[] = [];
	const googleOptions: unknown[] = [];
	const quotaCalls: string[] = [];
	let now = options.now ?? 2_000_000_000;
	const session = {
		userId,
		consumeQuota(kind: "search" | "photo") {
			quotaCalls.push(kind);
			return Promise.resolve(options.quotaAllowed ?? true);
		},
		resolveSearchContext(context: unknown) {
			contextCalls.push(context);
			return Promise.resolve(options.resolvedContext ?? null);
		},
	} as GooglePlacesSession;
	const dependencies: GooglePlacesDependencies = {
		authenticate() {
			return Promise.resolve((options.authenticated ?? true) ? session : null);
		},
		searchGoogle(query, maxResultCount, searchOptions?: unknown) {
			googleCalls.push(`search:${query}:${maxResultCount}`);
			googleOptions.push(searchOptions);
			return Promise.resolve([
				{
					name: "Gyeongbokgung",
					address: "Seoul",
					lat: 37.5796,
					lng: 126.977,
					category: "landmark",
					coverImage: "https://images.example/fallback.jpg",
					photoName,
				},
			]);
		},
		fetchGooglePhoto(name, width) {
			googleCalls.push(`photo:${name}:${width}`);
			return Promise.resolve("https://lh3.googleusercontent.com/photo");
		},
		nowEpochSeconds: () => now,
		createNonce: () => "00112233445566778899aabbccddeeff",
		signingKey,
	};
	return {
		handler: createGooglePlacesHandler(dependencies),
		contextCalls,
		googleCalls,
		googleOptions,
		quotaCalls,
		setNow(value) {
			now = value;
		},
	};
}

function searchRequest(body: unknown, token = authorization): Request {
	return new Request("https://project.supabase.co/functions/v1/google-places?action=search", {
		method: "POST",
		headers: { authorization: token, "content-type": "application/json" },
		body: JSON.stringify(body),
	});
}

function authenticatedGet(url: string, token = authorization): Request {
	return new Request(url, { headers: { authorization: token } });
}

function signRequest(body: unknown, token = authorization): Request {
	return new Request("https://project.supabase.co/functions/v1/google-places?action=sign", {
		method: "POST",
		headers: { authorization: token, "content-type": "application/json" },
		body: JSON.stringify(body),
	});
}

function signedUrlFor(value: unknown, name: string): string {
	if (
		typeof value !== "object" ||
		value === null ||
		!("photoUrls" in value) ||
		typeof value.photoUrls !== "object" ||
		value.photoUrls === null
	) {
		throw new TypeError("sign_response_shape");
	}
	const signed: unknown = (value.photoUrls as Record<string, unknown>)[name];
	if (typeof signed !== "string") throw new TypeError("signed_url_missing");
	return signed;
}

function photoUrlFrom(value: unknown): string {
	if (
		typeof value !== "object" ||
		value === null ||
		!("results" in value) ||
		!Array.isArray(value.results)
	) {
		throw new TypeError("search_response_shape");
	}
	const first: unknown = value.results[0];
	if (
		typeof first !== "object" ||
		first === null ||
		!("photoUrl" in first) ||
		typeof first.photoUrl !== "string"
	) {
		throw new TypeError("photo_url_missing");
	}
	return first.photoUrl;
}

describe("Google Places authenticated boundary", () => {
	it("returns bounded search results with a short-lived signed photo URL", async () => {
		// Given
		const testFixture = fixture();

		// When
		const response = await testFixture.handler(
			searchRequest({ query: "  palace  ", maxResultCount: 3 }),
		);
		const body: unknown = await response.json();

		// Then
		expect(response.status).toBe(200);
		expect(testFixture.googleCalls).toEqual(["search:palace:3"]);
		expect(testFixture.quotaCalls).toEqual(["search"]);
		expect(body).toEqual({
			results: [
				expect.objectContaining({
					photoName,
					photoUrl: expect.stringContaining("action=photo"),
				}),
			],
		});
		const signedUrl = new URL(photoUrlFrom(body));
		expect(signedUrl.searchParams.get("width")).toBe("800");
		expect(signedUrl.searchParams.get("expiry")).toBe("2000000300");
		expect(signedUrl.searchParams.get("nonce")).toBe(
			"00112233445566778899aabbccddeeff",
		);
		expect(signedUrl.searchParams.get("signature")).toHaveLength(43);
	});

	it("fetches a photo only after authentication signature and quota checks", async () => {
		// Given
		const testFixture = fixture();
		const search = await testFixture.handler(searchRequest({ query: "palace" }));
		const payload: unknown = await search.json();

		// When
		const response = await testFixture.handler(
			authenticatedGet(photoUrlFrom(payload)),
		);

		// Then
		expect(response.status).toBe(302);
		expect(response.headers.get("location")).toBe(
			"https://lh3.googleusercontent.com/photo",
		);
		expect(testFixture.googleCalls).toEqual([
			"search:palace:5",
			`photo:${photoName}:800`,
		]);
		expect(testFixture.quotaCalls).toEqual(["search", "photo"]);
	});

	it("rejects unauthenticated search before quota or Google access", async () => {
		// Given
		const testFixture = fixture({ authenticated: false });

		// When
		const response = await testFixture.handler(
			searchRequest(
				{
					query: "Seoul",
					searchKind: "city",
					context: { tripId: crypto.randomUUID() },
				},
				"",
			),
		);

		// Then
		expect(response.status).toBe(401);
		expect(testFixture.quotaCalls).toEqual([]);
		expect(testFixture.googleCalls).toEqual([]);
	});

	it("rejects malformed and oversized search input before quota or Google access", async () => {
		// Given
		const testFixture = fixture();
		const tripId = crypto.randomUUID();
		const requests = [
			searchRequest({ query: " ", maxResultCount: 5 }),
			searchRequest({ query: "x".repeat(101), maxResultCount: 5 }),
			searchRequest({ query: "palace", maxResultCount: 11 }),
			searchRequest({ query: "palace", searchKind: "neighborhood" }),
			searchRequest({ query: "palace", context: { stopId: crypto.randomUUID() } }),
			searchRequest({ query: "palace", context: { tripId: "not-a-uuid" } }),
			searchRequest({ query: "palace", context: { tripId, latitude: 37.5 } }),
			searchRequest({ query: "palace", context: { tripId, longitude: 127 } }),
		];

		// When
		const responses = await Promise.all(requests.map(testFixture.handler));

		// Then
		expect(responses.map((response) => response.status)).toEqual([
			400, 400, 400, 400, 400, 400, 400, 400,
		]);
		expect(testFixture.contextCalls).toEqual([]);
		expect(testFixture.quotaCalls).toEqual([]);
		expect(testFixture.googleCalls).toEqual([]);
	});

	it("keeps query-only search compatible while adding locality city search", async () => {
		// Given
		const legacy = fixture();
		const city = fixture();

		// When
		const legacyResponse = await legacy.handler(searchRequest({ query: "palace" }));
		const cityResponse = await city.handler(
			searchRequest({ query: "Seoul", searchKind: "city" }),
		);

		// Then
		expect(legacyResponse.status).toBe(200);
		expect(legacy.googleCalls).toEqual(["search:palace:5"]);
		expect(cityResponse.status).toBe(200);
		expect(city.googleCalls).toEqual(["search:Seoul:5"]);
		expect(city.googleOptions[0]).toEqual(
			expect.objectContaining({ searchKind: "city", includedType: "locality" }),
		);
	});

	it("resolves a stop to a server-owned 50km place bias before consuming quota", async () => {
		// Given
		const tripId = crypto.randomUUID();
		const stopId = crypto.randomUUID();
		const searchContext = { tripId, stopId };
		const testFixture = fixture({
			resolvedContext: {
				searchContext,
				latitude: 37.5665,
				longitude: 126.978,
			},
		});

		// When
		const response = await testFixture.handler(
			searchRequest({ query: "museum", searchKind: "place", context: searchContext }),
		);
		const body: unknown = await response.json();

		// Then
		expect(response.status).toBe(200);
		expect(testFixture.contextCalls).toEqual([searchContext]);
		expect(testFixture.quotaCalls).toEqual(["search"]);
		expect(testFixture.googleOptions[0]).toEqual(
			expect.objectContaining({
				searchKind: "place",
				locationBias: {
					circle: {
						center: { latitude: 37.5665, longitude: 126.978 },
						radius: 50_000,
					},
				},
			}),
		);
		expect(body).toEqual({
			results: [expect.objectContaining({ searchContext })],
		});
	});

	it("returns context_not_found for a foreign trip or stop before quota and Google", async () => {
		// Given
		const tripId = crypto.randomUUID();
		const stopId = crypto.randomUUID();
		const testFixture = fixture({ resolvedContext: null });

		// When
		const response = await testFixture.handler(
			searchRequest({
				query: "museum",
				searchKind: "place",
				context: { tripId, stopId },
			}),
		);

		// Then
		expect(response.status).toBe(404);
		expect(await response.json()).toEqual({ error: "context_not_found" });
		expect(testFixture.contextCalls).toEqual([{ tripId, stopId }]);
		expect(testFixture.quotaCalls).toEqual([]);
		expect(testFixture.googleCalls).toEqual([]);
	});

	it("checks an authorized context before applying the unchanged search quota gate", async () => {
		// Given
		const tripId = crypto.randomUUID();
		const testFixture = fixture({
			quotaAllowed: false,
			resolvedContext: {
				searchContext: { tripId },
				latitude: null,
				longitude: null,
			},
		});

		// When
		const response = await testFixture.handler(
			searchRequest({ query: "Seoul", searchKind: "city", context: { tripId } }),
		);

		// Then
		expect(response.status).toBe(429);
		expect(testFixture.contextCalls).toEqual([{ tripId }]);
		expect(testFixture.quotaCalls).toEqual(["search"]);
		expect(testFixture.googleCalls).toEqual([]);
	});

	it("rejects tampered and expired photo URLs before quota or Google access", async () => {
		// Given
		const testFixture = fixture();
		const search = await testFixture.handler(searchRequest({ query: "palace" }));
		const payload: unknown = await search.json();
		const signedUrl = photoUrlFrom(payload);
		const tampered = new URL(signedUrl);
		tampered.searchParams.set("width", "1200");
		const tamperedResponse = await testFixture.handler(
			authenticatedGet(tampered.toString()),
		);

		// When
		testFixture.setNow(2_000_000_301);
		const responses = [
			tamperedResponse,
			await testFixture.handler(authenticatedGet(signedUrl)),
			await testFixture.handler(authenticatedGet(signedUrl, "")),
		];

		// Then
		expect(responses.map((response) => response.status)).toEqual([403, 403, 401]);
		expect(testFixture.quotaCalls).toEqual(["search"]);
		expect(testFixture.googleCalls).toEqual(["search:palace:5"]);
	});

	it("rejects over-quota requests before Google access", async () => {
		// Given
		const testFixture = fixture({ quotaAllowed: false });

		// When
		const response = await testFixture.handler(searchRequest({ query: "palace" }));

		// Then
		expect(response.status).toBe(429);
		expect(testFixture.quotaCalls).toEqual(["search"]);
		expect(testFixture.googleCalls).toEqual([]);
	});

	it("signs a stored photo name for an authorized caller without calling Google", async () => {
		// Given
		const testFixture = fixture();

		// When
		const response = await testFixture.handler(
			signRequest({ names: [photoName], width: 800 }),
		);
		const body: unknown = await response.json();
		const signedUrl = signedUrlFor(body, photoName);
		const redirect = await testFixture.handler(authenticatedGet(signedUrl));

		// Then
		expect(response.status).toBe(200);
		expect(testFixture.googleCalls).toEqual([`photo:${photoName}:800`]);
		expect(testFixture.quotaCalls).toEqual(["photo"]);
		expect(redirect.status).toBe(302);
	});

	it("refuses signing for unauthenticated callers and malformed photo names", async () => {
		// Given
		const anonymous = fixture({ authenticated: false });
		const authorized = fixture();

		// When
		const responses = [
			await anonymous.handler(signRequest({ names: [photoName] })),
			await authorized.handler(signRequest({ names: ["../escape"] })),
			await authorized.handler(signRequest({ names: [] })),
		];

		// Then
		expect(responses.map((response) => response.status)).toEqual([401, 400, 400]);
		expect(authorized.googleCalls).toEqual([]);
	});

});
