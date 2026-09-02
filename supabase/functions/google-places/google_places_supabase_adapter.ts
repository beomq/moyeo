import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import type {
	GooglePlacesSession,
} from "./google_places_handler.ts";

export class GooglePlacesConfigurationError extends Error {
	override readonly name = "GooglePlacesConfigurationError";

	constructor() {
		super("google_places_configuration_unavailable");
	}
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
		};
	};
}
