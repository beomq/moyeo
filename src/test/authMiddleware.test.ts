import { describe, expect, it } from "bun:test";
import { isPublicUnauthenticatedPath } from "@/lib/supabase/middleware";

describe("auth middleware public path policy", () => {
  it("allows login, OAuth callback, and invite links before authentication", () => {
    // Given: 초대 링크는 비로그인 상태에서도 초대 카드를 보여줘야 하므로 공개 경로다.
    const publicPaths = ["/login", "/auth/callback", "/auth/callback/provider", "/trips/invite/sample-token"];

    // When / Then
    for (const path of publicPaths) {
      expect(isPublicUnauthenticatedPath(path)).toBe(true);
    }
  });

  it("blocks app, API, and callback-lookalike routes before authentication", () => {
    // Given
    const protectedPaths = ["/", "/trips", "/trips/sample-trip", "/mypage", "/api/places/search", "/auth/callbackevil"];

    // When / Then
    for (const path of protectedPaths) {
      expect(isPublicUnauthenticatedPath(path)).toBe(false);
    }
  });
});
