import { describe, expect, it } from "bun:test";
import { decideInviteAcceptance } from "@/lib/invite";

describe("invite", () => {
  it("accepts active invite as viewer before expiry and usage limit", () => {
    // Given
    const invite = { isActive: true, expiresAt: new Date("2026-06-04T00:00:00Z"), usedCount: 0, maxUses: 10 };

    // When
    const decision = decideInviteAcceptance(invite, new Date("2026-06-03T00:00:00Z"));

    // Then
    expect(decision).toEqual({ kind: "accepted", role: "viewer" });
  });

  it("rejects exhausted invite", () => {
    // Given
    const invite = { isActive: true, expiresAt: new Date("2026-06-04T00:00:00Z"), usedCount: 10, maxUses: 10 };

    // When
    const decision = decideInviteAcceptance(invite, new Date("2026-06-03T00:00:00Z"));

    // Then
    expect(decision).toEqual({ kind: "exhausted" });
  });
});
