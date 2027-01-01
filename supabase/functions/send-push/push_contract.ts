import { z } from "npm:zod@4.1.5";

const pushRequestSchema = z
	.object({ tripId: z.uuid().brand<"TripId">() })
	.strict()
	.readonly();

export const pushMessageSchema = z
	.object({
		notification_id: z.uuid(),
		recipient_id: z.uuid(),
		title: z.string().min(1).max(200),
		body: z.string().max(500),
		url: z.string().regex(/^\/trips\/[0-9a-f-]+(?:\?tab=expenses)?$/u),
	})
	.strict()
	.readonly();

export type PushRequest = z.infer<typeof pushRequestSchema>;
export type PushMessage = z.infer<typeof pushMessageSchema>;

export type ClaimOutcome =
	| { readonly kind: "denied" }
	| { readonly kind: "claimed"; readonly messages: readonly PushMessage[] };

export interface PushAuthorizer {
	identify(accessToken: string): Promise<string | null>;
	/** Takes what the trip has not sent yet. What is taken is never handed out again. */
	claim(actorId: string, tripId: PushRequest["tripId"]): Promise<ClaimOutcome>;
}

export interface PushDispatcher {
	dispatch(messages: readonly PushMessage[]): Promise<void>;
}

/** The project has no usable Firebase service account, so no phone can be reached. */
export class PushNotConfiguredError extends Error {
	override readonly name = "PushNotConfiguredError";

	constructor(readonly reason: "missing_key" | "unreadable_key") {
		super(reason);
	}
}

export function parsePushRequest(value: unknown): PushRequest | null {
	const parsed = pushRequestSchema.safeParse(value);
	return parsed.success ? parsed.data : null;
}
