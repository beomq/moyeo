import { describe, expect, it } from "bun:test";
import { validateViewerScopedTripRoute } from "@/lib/workspaceRouteBoundary";
import { tripIdSchema, viewerIdSchema } from "@/lib/workspaceIdentity";

const viewerA = "00000000-0000-4000-8000-0000000000a1";
const viewerB = "00000000-0000-4000-8000-0000000000b2";
const tripId = "00000000-0000-4000-8000-0000000000c3";

describe("viewer-scoped trip route boundary", () => {
  it("rejects a viewer payload that does not match the authenticated viewer", () => {
    // Given
    const input = {
      authenticatedViewerId: viewerA,
      routeParams: { tripId },
      payloadViewerId: viewerB,
    };

    // When
    const result = validateViewerScopedTripRoute(input);

    // Then
    expect(result).toEqual({ kind: "denied" });
  });

  it("parses matching viewer and trip IDs at the route boundary", () => {
    // Given
    const input = {
      authenticatedViewerId: viewerA,
      routeParams: { tripId },
      payloadViewerId: viewerA,
    };

    // When
    const result = validateViewerScopedTripRoute(input);

    // Then
    expect(result.kind).toBe("authorized");
    if (result.kind === "authorized") {
      expect(result.request.viewerId).toBe(viewerIdSchema.parse(viewerA));
      expect(result.request.tripId).toBe(tripIdSchema.parse(tripId));
    }
  });
});
