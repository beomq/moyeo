import { describe, expect, it } from "bun:test";
import {
  parseWorkspaceResponse,
  WorkspacePayloadError,
} from "@/lib/workspacePayload";
import { viewerIdSchema } from "@/lib/workspaceIdentity";

const viewerA = viewerIdSchema.parse("00000000-0000-4000-8000-0000000000a1");
const viewerB = viewerIdSchema.parse("00000000-0000-4000-8000-0000000000b2");

describe("workspace API payload boundary", () => {
  it("rejects a response envelope for a different authenticated viewer", () => {
    // Given
    const payload = { viewerId: viewerB, workspace: null };

    // When / Then
    expect(() => parseWorkspaceResponse(payload, viewerA)).toThrow(
      WorkspacePayloadError,
    );
  });

  it("fails closed when the workspace envelope omits required identity fields", () => {
    // Given
    const payload = { viewerId: viewerA, workspace: { source: "supabase" } };

    // When / Then
    expect(() => parseWorkspaceResponse(payload, viewerA)).toThrow(
      WorkspacePayloadError,
    );
  });
});
