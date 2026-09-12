import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import type { SearchContext } from "./google_places_contract.ts";
import type { GooglePlacesSession } from "./google_places_handler.ts";

export class GooglePlacesConfigurationError extends Error {
	override readonly name = "GooglePlacesConfigurationError";

	constructor() {
		super("google_places_configuration_unavailable");
	}
}

function resolvedCoordinates(
	value: unknown,
): { readonly latitude: number | null; readonly longitude: number | null } | null {
	if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
	const latitude = "latitude" in value ? value.latitude : undefined;
	const longitude = "longitude" in value ? value.longitude : undefined;
	if (
		(latitude !== null && typeof latitude !== "number") ||
		(longitude !== null && typeof longitude !== "number") ||
		(latitude === null) !== (longitude === null)
	) {
		return null;
	}
	return { latitude, longitude };
}

export function createGooglePlacesAuthenticator(
	supabaseUrl: string,
	anonKey: string,
): (token: string) => Promise<GooglePlacesSession | null> {
	return async (token) => {
		const client = createClient(supabaseUrl, anonKey, {
			auth: { autoRefreshToken: false, persistSession: false },
			global: { headers: { Authorization: `Bearer ${token}` } },
		});
		const { data, error } = await client.auth.getUser();
		if (error !== null || data.user === null) return null;
		return {
			userId: data.user.id,
			async consumeQuota(kind) {
				const result = await client.rpc("consume_google_places_quota", {
					p_kind: kind,
				});
				if (result.error !== null || typeof result.data !== "boolean")
					throw new GooglePlacesConfigurationError();
				return result.data;
			},
			async resolveSearchContext(context: SearchContext) {
				const result = await client.rpc("resolve_google_places_search_context", {
					p_trip_id: context.tripId,
					p_stop_id: context.stopId ?? null,
					p_city_id: context.cityId ?? null,
				});
				if (result.error !== null) throw new GooglePlacesConfigurationError();
				if (result.data === null) return null;
				const coordinates = resolvedCoordinates(result.data);
				if (coordinates === null) throw new GooglePlacesConfigurationError();
				return { searchContext: context, ...coordinates };
			},
		};
	};
}
