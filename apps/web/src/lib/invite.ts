import { z } from "zod";

export const invitePayloadSchema = z.object({
  token: z.string().min(16),
  userId: z.string().uuid()
});

export type InvitePayload = z.infer<typeof invitePayloadSchema>;

export type InviteState = {
  readonly isActive: boolean;
  readonly expiresAt: Date;
  readonly usedCount: number;
  readonly maxUses: number;
};

export type InviteDecision =
  | { readonly kind: "accepted"; readonly role: "viewer" }
  | { readonly kind: "expired" }
  | { readonly kind: "inactive" }
  | { readonly kind: "exhausted" };

export function decideInviteAcceptance(invite: InviteState, now: Date): InviteDecision {
  if (!invite.isActive) {
    return { kind: "inactive" };
  }
  if (invite.expiresAt.getTime() <= now.getTime()) {
    return { kind: "expired" };
  }
  if (invite.usedCount >= invite.maxUses) {
    return { kind: "exhausted" };
  }
  return { kind: "accepted", role: "viewer" };
}
