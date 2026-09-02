import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import { z } from "npm:zod@4.1.5";
import {
	pushMessageSchema,
	type PushAuthorizer,
} from "./push_contract.ts";

const claimRowsSchema = z.array(pushMessageSchema);

type SupabaseAuthorizationConfig = {
	readonly url: string;
	readonly anonKey: string;
};

export class PushAuthorizationUnavailableError extends Error {
	override readonly name = "PushAuthorizationUnavailableError";

	constructor(readonly reason: "invalid_claim_response") {
		super(reason);
	}
}

export function createSupabasePushAuthorizer(
	config: SupabaseAuthorizationConfig,
): PushAuthorizer {
	return {
		async authorize(accessToken, input) {
			const client = createClient(config.url, config.anonKey, {
				auth: { autoRefreshToken: false, persistSession: false },
				global: { headers: { Authorization: `Bearer ${accessToken}` } },
			});
			const { data, error } = await client.rpc("claim_push_event", {
				p_trip_id: input.tripId,
				p_event_type: input.eventType,
				p_entity_id: input.entityId,
				p_dedupe_key: input.dedupeKey,
			});
			if (error !== null) return { kind: "denied" };
			const parsed = claimRowsSchema.safeParse(data);
			if (!parsed.success) {
				throw new PushAuthorizationUnavailableError("invalid_claim_response");
			}
			return { kind: "accepted", messages: parsed.data };
		},
	};
}
