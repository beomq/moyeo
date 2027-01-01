import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import { z } from "npm:zod@4.1.5";
import {
	type PushAuthorizer,
	type PushMessage,
	pushMessageSchema,
} from "./push_contract.ts";

const claimRowsSchema = z.array(z.unknown());
const deniedCode = "42501";

/** All rows are claimed by now, so one that cannot be sent is left out alone. */
function sendable(row: unknown): readonly PushMessage[] {
	const parsed = pushMessageSchema.safeParse(row);
	if (parsed.success) return [parsed.data];
	console.error("send_push_notice_skipped");
	return [];
}

type SupabaseAuthorizationConfig = {
	readonly url: string;
	readonly serviceRoleKey: string;
};

export class PushAuthorizationUnavailableError extends Error {
	override readonly name = "PushAuthorizationUnavailableError";

	constructor(readonly reason: "claim_failed" | "invalid_claim_response") {
		super(reason);
	}
}

export function createSupabasePushAuthorizer(
	config: SupabaseAuthorizationConfig,
): PushAuthorizer {
	const service = createClient(config.url, config.serviceRoleKey, {
		auth: { autoRefreshToken: false, persistSession: false },
	});
	return {
		async identify(accessToken) {
			const { data, error } = await service.auth.getUser(accessToken);
			return error === null ? data.user.id : null;
		},
		async claim(actorId, tripId) {
			const { data, error } = await service.rpc("claim_trip_pushes", {
				p_actor_id: actorId,
				p_trip_id: tripId,
			});
			if (error?.code === deniedCode) return { kind: "denied" };
			if (error !== null) {
				throw new PushAuthorizationUnavailableError("claim_failed");
			}
			const parsed = claimRowsSchema.safeParse(data);
			if (!parsed.success) {
				throw new PushAuthorizationUnavailableError("invalid_claim_response");
			}
			return { kind: "claimed", messages: parsed.data.flatMap(sendable) };
		},
	};
}
