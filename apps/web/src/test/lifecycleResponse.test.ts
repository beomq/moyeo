import { describe, expect, it } from "bun:test";
import { parseLifecycleCompletedResponse } from "@/lib/lifecycleResponse";

describe("private lifecycle response boundary", () => {
  it("accepts only the completed terminal response", () => {
    // Given
    const response: { readonly status: "completed" } = { status: "completed" };

    // When
    const parsed = parseLifecycleCompletedResponse(response);

    // Then
    expect(parsed).toEqual(response);
  });

  it("rejects failed or detail-bearing responses", () => {
    // Given / When / Then
    expect(() => parseLifecycleCompletedResponse({ status: "failed" })).toThrow();
    expect(() => parseLifecycleCompletedResponse({ status: "completed", jobId: "hidden" })).toThrow();
  });
});
