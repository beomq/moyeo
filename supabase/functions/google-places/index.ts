import { createGooglePlacesUpstream } from "./google_places_google_adapter.ts";
import { createGooglePlacesHandler } from "./google_places_handler.ts";
import { createGooglePlacesAuthenticator } from "./google_places_supabase_adapter.ts";

class GooglePlacesConfigurationError extends Error {
	override readonly name = "GooglePlacesConfigurationError";

	constructor(readonly variable: string) {
		super("google_places_configuration_unavailable");
	}
}

function requiredEnvironment(variable: string): string {
	const value = Deno.env.get(variable);
	if (value === undefined || value.length === 0)
		throw new GooglePlacesConfigurationError(variable);
	return value;
}

function signingKey(): Uint8Array {
	const key = new TextEncoder().encode(
		requiredEnvironment("GOOGLE_PLACES_PHOTO_SIGNING_KEY"),
	);
	if (key.byteLength < 32)
		throw new GooglePlacesConfigurationError(
			"GOOGLE_PLACES_PHOTO_SIGNING_KEY",
		);
	return key;
}

function nonce(): string {
	return [...crypto.getRandomValues(new Uint8Array(16))]
		.map((byte) => byte.toString(16).padStart(2, "0"))
		.join("");
}

const upstream = createGooglePlacesUpstream(
	requiredEnvironment("GOOGLE_PLACES_API_KEY"),
);
const handler = createGooglePlacesHandler({
	authenticate: createGooglePlacesAuthenticator(
		requiredEnvironment("SUPABASE_URL"),
		requiredEnvironment("SUPABASE_ANON_KEY"),
	),
	searchGoogle: upstream.searchGoogle,
	fetchGooglePhoto: upstream.fetchGooglePhoto,
	nowEpochSeconds: () => Math.floor(Date.now() / 1_000),
	createNonce: nonce,
	signingKey: signingKey(),
});

Deno.serve(handler);
