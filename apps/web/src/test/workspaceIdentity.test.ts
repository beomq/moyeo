import { describe, expect, it } from "bun:test";
import { QueryClient } from "@tanstack/react-query";
import {
  createViewerIdentityCoordinator,
  logoutAfterClearingQueryCache,
  photoQueryKey,
  tripIdSchema,
  viewerScopedCacheIdentity,
  viewerIdSchema,
  workspaceQueryKey,
} from "@/lib/workspaceIdentity";

const viewerA = viewerIdSchema.parse("00000000-0000-4000-8000-0000000000a1");
const viewerB = viewerIdSchema.parse("00000000-0000-4000-8000-0000000000b2");
const tripId = tripIdSchema.parse("00000000-0000-4000-8000-0000000000c3");

describe("viewer-scoped workspace cache identity", () => {
  it("builds one schema-versioned viewer and trip identity for both resources", () => {
    // Given
    const expected = [2, viewerA, tripId] as const;

    // When
    const identity = viewerScopedCacheIdentity(viewerA, tripId);

    // Then
    expect(identity).toEqual(expected);
  });

  it("separates an A workspace and photos from B on the same trip", () => {
    // Given
    const queryClient = new QueryClient();
    const aWorkspaceKey = workspaceQueryKey(viewerA, tripId);
    const aPhotosKey = photoQueryKey(viewerA, tripId);
    const bWorkspaceKey = workspaceQueryKey(viewerB, tripId);
    queryClient.setQueryData(aWorkspaceKey, { privateExpenseId: "a-private" });
    queryClient.setQueryData(aPhotosKey, [{ privatePhotoId: "a-private-photo" }]);

    // When
    const coordinator = createViewerIdentityCoordinator(queryClient, viewerA);
    coordinator.transition(viewerB);

    // Then
    expect(queryClient.getQueryData(aWorkspaceKey)).toBeUndefined();
    expect(queryClient.getQueryData(aPhotosKey)).toBeUndefined();
    expect(queryClient.getQueryData(bWorkspaceKey)).toBeUndefined();
  });

  it("reuses the same key without eviction for a same-viewer token refresh", () => {
    // Given
    const queryClient = new QueryClient();
    const key = workspaceQueryKey(viewerA, tripId);
    queryClient.setQueryData(key, { privateExpenseId: "a-private" });
    const coordinator = createViewerIdentityCoordinator(queryClient, viewerA);

    // When
    coordinator.transition(viewerA);

    // Then
    expect(
      queryClient.getQueryData<{ readonly privateExpenseId: string }>(key),
    ).toEqual({ privateExpenseId: "a-private" });
  });

  it("evicts prior-viewer cache before publishing the next viewer", () => {
    // Given
    const queryClient = new QueryClient();
    const key = workspaceQueryKey(viewerA, tripId);
    const history: string[] = [];
    queryClient.setQueryData(key, { privateExpenseId: "a-private" });
    queryClient.getQueryCache().subscribe((event) => {
      if (event.type === "removed") history.push("removed");
    });
    const coordinator = createViewerIdentityCoordinator(queryClient, viewerA);
    coordinator.subscribe((snapshot) => history.push(`published:${snapshot.viewerId}`));

    // When
    coordinator.transition(viewerB);

    // Then
    expect(history).toEqual(["removed", `published:${viewerB}`]);
  });

  it("clears the client before signout and hard navigation", async () => {
    // Given
    const queryClient = new QueryClient();
    const history: string[] = [];
    const key = workspaceQueryKey(viewerA, tripId);
    queryClient.setQueryData(key, { privateExpenseId: "a-private" });
    queryClient.getQueryCache().subscribe((event) => {
      if (event.type === "removed") history.push("cleared");
    });

    // When
    await logoutAfterClearingQueryCache({
      queryClient,
      signOut: async () => {
        history.push("signout");
      },
      hardNavigate: () => {
        history.push("navigate");
      },
    });

    // Then
    expect(history).toEqual(["cleared", "signout", "navigate"]);
  });
});
