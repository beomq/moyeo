import type { SupabaseClient } from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import type { ReadyPrivacyFixture } from "./expense_privacy_fixture";

const inviteRoles = ["editor", "viewer"] as const;

export type InviteRole = (typeof inviteRoles)[number];

export type InviteRequest = {
	readonly tripId: string;
	readonly role: InviteRole;
	readonly email?: string;
	readonly expiresAt?: string;
	readonly maxUses?: number;
};

export const inviteTokenSchema = z.string().regex(/^[A-Za-z0-9_-]{22}$/);
export const inviteMetadataSchema = z
	.object({
		created_by: z.string().uuid(),
		email: z.string().email().nullable(),
		max_uses: z.number().int(),
		role: z.enum(inviteRoles),
	})
	.strict();
export const acceptedMemberSchema = z
	.object({
		role: z.enum(["owner", "editor", "viewer"]),
		status: z.literal("accepted"),
	})
	.strict();
export const inviteUseSchema = z.object({ used_count: z.number().int() }).strict();
export const uuidSchema = z.string().uuid();

export async function issueInvite(
	client: SupabaseClient,
	request: InviteRequest,
): Promise<string> {
	const result = await client.rpc("create_trip_invite", {
		p_trip_id: request.tripId,
		p_role: request.role,
		...(request.email === undefined ? {} : { p_email: request.email }),
		...(request.expiresAt === undefined
			? {}
			: { p_expires_at: request.expiresAt }),
		...(request.maxUses === undefined ? {} : { p_max_uses: request.maxUses }),
	});
	if (result.error !== null) {
		throw new TypeError("task5_issue_failed");
	}
	const parsed = inviteTokenSchema.safeParse(result.data);
	if (!parsed.success) {
		throw new TypeError("task5_issue_response_invalid");
	}
	return parsed.data;
}

export async function emailFor(
	ready: ReadyPrivacyFixture,
	userId: string,
): Promise<string> {
	const result = await ready.admin.auth.admin.getUserById(userId);
	const email = result.data.user?.email;
	if (result.error !== null || email === undefined) {
		throw new TypeError("task5_email_unavailable");
	}
	return email;
}

export function syntheticInviteToken(): string {
	return crypto.randomUUID().replaceAll("-", "");
}
