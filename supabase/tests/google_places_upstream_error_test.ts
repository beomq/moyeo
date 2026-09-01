import { describe, expect, it } from "bun:test";
import {
	createGooglePlacesHandler,
	type GooglePlacesDependencies,
} from "../functions/google-places/google_places_handler.ts";

const signingKey = new TextEncoder().encode(
	"test-signing-key-with-at-least-thirty-two-bytes",
);

describe("Google Places upstream boundary", () => {
	it("normalizes upstream failures without exposing provider details", async () => {
		// Given
		const dependencies: GooglePlacesDependencies = {
			authenticate() {
				return Promise.resolve({
					userId: "00000000-0000-4000-8000-000000000021",
					consumeQuota: () => Promise.resolve(true),
				});
			},
			searchGoogle() {
				return Promise.reject(
					new Error("GOOGLE_PLACES_API_KEY=server-secret raw upstream body"),
				);
			},
			fetchGooglePhoto() {
				return Promise.reject(new Error("unused"));
			},
			nowEpochSeconds: () => 2_000_000_000,
			createNonce: () => "00112233445566778899aabbccddeeff",
			signingKey,
		};
		const handler = createGooglePlacesHandler(dependencies);
		const request = new Request(
			"https://project.supabase.co/functions/v1/google-places?action=search",
			{
				method: "POST",
				headers: {
					authorization: "Bearer locally-valid-token",
					"content-type": "application/json",
				},
				body: JSON.stringify({ query: "palace" }),
			},
		);

		// When
		const response = await handler(request);
		const body = await response.text();

		// Then
		expect(response.status).toBe(502);
		expect(body).toBe('{"error":"upstream_unavailable"}');
		expect(body).not.toContain("server-secret");
	});
});
