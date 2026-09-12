import {
	hasValidPhotoSignature,
	parsePhotoInput,
	parseSearchInput,
	parseSignInput,
	signPhotoInput,
	type GooglePlace,
	type GoogleSearchOptions,
	type QuotaKind,
	type ResolvedSearchContext,
	type SearchContext,
} from "./google_places_contract.ts";

export type GooglePlacesSession = {
	readonly userId: string;
	readonly consumeQuota: (kind: QuotaKind) => Promise<boolean>;
	readonly resolveSearchContext?: (
		context: SearchContext,
	) => Promise<ResolvedSearchContext | null>;
};

export type GooglePlacesDependencies = {
	readonly authenticate: (token: string) => Promise<GooglePlacesSession | null>;
	readonly searchGoogle: (
		query: string,
		maxResultCount: number,
		options?: GoogleSearchOptions,
	) => Promise<readonly GooglePlace[]>;
	readonly fetchGooglePhoto: (name: string, width: number) => Promise<string>;
	readonly nowEpochSeconds: () => number;
	readonly createNonce: () => string;
	readonly signingKey: Uint8Array;
};

const corsHeaders = {
	"access-control-allow-origin": "*",
	"access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
	"access-control-allow-methods": "GET, POST, OPTIONS",
} as const;

function jsonResponse(body: object, status: number): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: {
			...corsHeaders,
			"content-type": "application/json",
			"cache-control": "no-store",
		},
	});
}

function bearerToken(request: Request): string | null {
	const match = request.headers
		.get("authorization")
		?.match(/^Bearer ([A-Za-z0-9._~-]{1,4096})$/u);
	return match?.[1] ?? null;
}

async function requestJson(request: Request): Promise<unknown | null> {
	try {
		return await request.json();
	} catch (error) {
		if (error instanceof SyntaxError || error instanceof TypeError) return null;
		throw error;
	}
}

async function quotaRejection(
	session: GooglePlacesSession,
	kind: QuotaKind,
): Promise<Response | null> {
	try {
		return (await session.consumeQuota(kind))
			? null
			: jsonResponse({ error: "quota_exceeded" }, 429);
	} catch (error) {
		if (error instanceof Error)
			return jsonResponse({ error: "service_unavailable" }, 503);
		throw error;
	}
}

function signedPhotoUrl(
	requestUrl: URL,
	input: {
		readonly name: string;
		readonly width: number;
		readonly expiry: number;
		readonly nonce: string;
	},
	signature: string,
): string {
	const url = new URL(requestUrl);
	url.search = "";
	url.searchParams.set("action", "photo");
	url.searchParams.set("name", input.name);
	url.searchParams.set("width", String(input.width));
	url.searchParams.set("expiry", String(input.expiry));
	url.searchParams.set("nonce", input.nonce);
	url.searchParams.set("signature", signature);
	return url.toString();
}

export function createGooglePlacesHandler(
	dependencies: GooglePlacesDependencies,
): (request: Request) => Promise<Response> {
	return async (request) => {
		if (request.method === "OPTIONS")
			return new Response(null, { status: 204, headers: corsHeaders });
		const token = bearerToken(request);
		if (token === null) return jsonResponse({ error: "unauthorized" }, 401);
		let session: GooglePlacesSession | null;
		try {
			session = await dependencies.authenticate(token);
		} catch (error) {
			if (error instanceof Error)
				return jsonResponse({ error: "service_unavailable" }, 503);
			throw error;
		}
		if (session === null) return jsonResponse({ error: "unauthorized" }, 401);
		const url = new URL(request.url);
		const action = url.searchParams.get("action");

		if (action === "search") {
			if (request.method !== "POST")
				return jsonResponse({ error: "method_not_allowed" }, 405);
			const input = parseSearchInput(await requestJson(request));
			if (input === null) return jsonResponse({ error: "invalid_request" }, 400);

			let resolvedContext: ResolvedSearchContext | null = null;
			if (input.context !== undefined) {
				if (session.resolveSearchContext === undefined)
					return jsonResponse({ error: "service_unavailable" }, 503);
				try {
					resolvedContext = await session.resolveSearchContext(input.context);
				} catch (error) {
					if (error instanceof Error)
						return jsonResponse({ error: "service_unavailable" }, 503);
					throw error;
				}
				if (resolvedContext === null)
					return jsonResponse({ error: "context_not_found" }, 404);
			}

			const rejection = await quotaRejection(session, "search");
			if (rejection !== null) return rejection;
			try {
				let searchOptions: GoogleSearchOptions | undefined;
				if (input.searchKind !== undefined || resolvedContext !== null) {
					const searchKind = input.searchKind ?? "place";
					const locationBias =
						searchKind === "place" &&
						resolvedContext !== null &&
						resolvedContext.latitude !== null &&
						resolvedContext.longitude !== null
							? {
								circle: {
									center: {
										latitude: resolvedContext.latitude,
										longitude: resolvedContext.longitude,
									},
									radius: 50_000 as const,
								},
							}
							: undefined;
					searchOptions = {
						searchKind,
						...(searchKind === "city" ? { includedType: "locality" as const } : {}),
						...(locationBias === undefined ? {} : { locationBias }),
					};
				}
				const places = await dependencies.searchGoogle(
					input.query,
					input.maxResultCount,
					searchOptions,
				);
				const results = await Promise.all(
					places.map(async (place) => {
						const identity = {
							...place,
							provider: "google_places" as const,
							providerPlaceId: place.providerPlaceId ?? null,
							countryIso2: place.countryIso2 ?? null,
							admin1Name: place.admin1Name ?? null,
							cityName: place.cityName ?? null,
							searchContext: resolvedContext?.searchContext ?? null,
						};
						if (place.photoName === null) return { ...identity, photoUrl: null };
						const photo = {
							name: place.photoName,
							width: 800,
							expiry: dependencies.nowEpochSeconds() + 300,
							nonce: dependencies.createNonce(),
						};
						const signature = await signPhotoInput(
							photo,
							session.userId,
							dependencies.signingKey,
						);
						return {
							...identity,
							photoUrl: signedPhotoUrl(url, photo, signature),
						};
					}),
				);
				return jsonResponse({ results }, 200);
			} catch (error) {
				if (error instanceof Error)
					return jsonResponse({ error: "upstream_unavailable" }, 502);
				throw error;
			}
		}

		if (action === "sign") {
			if (request.method !== "POST")
				return jsonResponse({ error: "method_not_allowed" }, 405);
			const input = parseSignInput(await requestJson(request));
			if (input === null) return jsonResponse({ error: "invalid_request" }, 400);
			const expiry = dependencies.nowEpochSeconds() + 300;
			const photoUrls: Record<string, string> = {};
			for (const name of input.names) {
				const photo = {
					name,
					width: input.width,
					expiry,
					nonce: dependencies.createNonce(),
				};
				const signature = await signPhotoInput(
					photo,
					session.userId,
					dependencies.signingKey,
				);
				photoUrls[name] = signedPhotoUrl(url, photo, signature);
			}
			return jsonResponse({ photoUrls, expiry }, 200);
		}

		if (action === "photo") {
			if (request.method !== "GET")
				return jsonResponse({ error: "method_not_allowed" }, 405);
			const input = parsePhotoInput(url);
			const now = dependencies.nowEpochSeconds();
			if (
				input === null ||
				input.expiry <= now ||
				input.expiry > now + 300 ||
				!(await hasValidPhotoSignature(
					input,
					session.userId,
					dependencies.signingKey,
				))
			) {
				return jsonResponse({ error: "invalid_photo_token" }, 403);
			}
			const rejection = await quotaRejection(session, "photo");
			if (rejection !== null) return rejection;
			try {
				const location = await dependencies.fetchGooglePhoto(input.name, input.width);
				return new Response(null, {
					status: 302,
					headers: { ...corsHeaders, location, "cache-control": "private, max-age=300" },
				});
			} catch (error) {
				if (error instanceof Error)
					return jsonResponse({ error: "upstream_unavailable" }, 502);
				throw error;
			}
		}
		return jsonResponse({ error: "invalid_action" }, 400);
	};
}
