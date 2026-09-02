import { z } from "npm:zod@4.1.5";

const EVENT_TYPES = [
	"member_join",
	"deposit_request",
	"settlement",
] as const;

const tripIdSchema = z.uuid().brand<"TripId">();
const entityIdSchema = z.uuid().brand<"EntityId">();
const dedupeKeySchema = z
	.string()
	.min(1)
	.max(80)
	.regex(/^[A-Za-z0-9:_-]+$/u)
	.brand<"DedupeKey">();

const pushEventInputSchema = z
	.object({
		tripId: tripIdSchema,
		eventType: z.enum(EVENT_TYPES),
		entityId: entityIdSchema,
		dedupeKey: dedupeKeySchema,
	})
	.strict()
	.readonly();

export const pushMessageSchema = z
	.object({
		recipient_id: z.uuid(),
		title: z.string().min(1).max(200),
		body: z.string().max(500),
		url: z.string().regex(/^\/trips\/[0-9a-f-]+(?:\/expenses)?$/u),
	})
	.strict()
	.readonly();

export type PushEventInput = z.infer<typeof pushEventInputSchema>;
export type PushMessage = z.infer<typeof pushMessageSchema>;

export type AuthorizationOutcome =
	| { readonly kind: "denied" }
	| { readonly kind: "accepted"; readonly messages: readonly PushMessage[] };

export interface PushAuthorizer {
	authorize(
		accessToken: string,
		input: PushEventInput,
	): Promise<AuthorizationOutcome>;
}

export interface PushDispatcher {
	dispatch(messages: readonly PushMessage[]): Promise<void>;
}

export function parsePushEventInput(value: unknown): PushEventInput | null {
	const parsed = pushEventInputSchema.safeParse(value);
	return parsed.success ? parsed.data : null;
}
