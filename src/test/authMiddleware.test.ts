import { describe, expect, it } from "bun:test";
import { isPublicUnauthenticatedPath } from "@/lib/supabase/middleware";

describe("auth middleware public path policy", () => {
  it("allows only login and OAuth callback before authentication", () => {
    // Given
    const publicPaths = ["/login", "/auth/callback", "/auth/callback/provider"];

    // When / Then
    for (const path of publicPaths) {
      expect(isPublicUnauthenticatedPath(path)).toBe(true);
    }
  });

  it("blocks app, invite, API, and callback-lookalike routes before authentication", () => {
    // Given
    const protectedPaths = ["/", "/trips", "/trips/sample-trip", "/trips/invite/sample-token", "/mypage", "/api/places/search", "/auth/callbackevil"];

    // When / Then
    for (const path of protectedPaths) {
      expect(isPublicUnauthenticatedPath(path)).toBe(false);
    }
  });
});
