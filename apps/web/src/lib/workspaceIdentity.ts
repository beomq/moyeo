import type { QueryClient, QueryKey } from "@tanstack/react-query";
import { z } from "zod";

export const workspaceCacheSchemaVersion = 2 as const;

export const viewerIdSchema = z.string().uuid().brand<"ViewerId">();
export const tripIdSchema = z.string().uuid().brand<"TripId">();

export type ViewerId = z.infer<typeof viewerIdSchema>;
export type TripId = z.infer<typeof tripIdSchema>;

const viewerScopedResourceSchema = z.enum(["tripWorkspace", "tripPhotos"]);
const viewerScopedQueryKeySchema = z.tuple([
  viewerScopedResourceSchema,
  z.literal(workspaceCacheSchemaVersion),
  viewerIdSchema,
  tripIdSchema,
]);

export type ViewerScopedQueryKey = z.infer<typeof viewerScopedQueryKeySchema>;

export function viewerScopedCacheIdentity(viewerId: ViewerId, tripId: TripId) {
  return [workspaceCacheSchemaVersion, viewerId, tripId] as const;
}

export function workspaceQueryKey(viewerId: ViewerId, tripId: TripId) {
  return ["tripWorkspace", ...viewerScopedCacheIdentity(viewerId, tripId)] as const;
}

export function photoQueryKey(viewerId: ViewerId, tripId: TripId) {
  return ["tripPhotos", ...viewerScopedCacheIdentity(viewerId, tripId)] as const;
}

export function parseTripId(value: unknown): TripId | null {
  const parsed = tripIdSchema.safeParse(value);
  return parsed.success ? parsed.data : null;
}

export function parseViewerId(value: unknown): ViewerId | null {
  const parsed = viewerIdSchema.safeParse(value);
  return parsed.success ? parsed.data : null;
}

export function isViewerScopedQueryKey(queryKey: QueryKey): boolean {
  return viewerScopedQueryKeySchema.safeParse(queryKey).success;
}

export type ViewerIdentitySnapshot = {
  readonly viewerId: ViewerId | null;
  readonly revision: number;
};

export type ViewerIdentityCoordinator = {
  readonly snapshot: () => ViewerIdentitySnapshot;
  readonly subscribe: (listener: (snapshot: ViewerIdentitySnapshot) => void) => () => void;
  readonly transition: (nextViewerId: ViewerId | null) => ViewerIdentitySnapshot;
};

export function createViewerIdentityCoordinator(
  queryClient: QueryClient,
  initialViewerId: ViewerId | null,
): ViewerIdentityCoordinator {
  let currentSnapshot: ViewerIdentitySnapshot = {
    viewerId: initialViewerId,
    revision: 0,
  };
  const listeners = new Set<(snapshot: ViewerIdentitySnapshot) => void>();

  function publish(nextViewerId: ViewerId | null): ViewerIdentitySnapshot {
    currentSnapshot = {
      viewerId: nextViewerId,
      revision: currentSnapshot.revision + 1,
    };
    for (const listener of listeners) {
      listener(currentSnapshot);
    }
    return currentSnapshot;
  }

  return {
    snapshot: () => currentSnapshot,
    subscribe: (listener) => {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
    transition: (nextViewerId) => {
      if (currentSnapshot.viewerId === nextViewerId) {
        return currentSnapshot;
      }
      queryClient.clear();
      return publish(nextViewerId);
    },
  };
}

type LogoutAfterClearingQueryCacheInput = {
  readonly queryClient: QueryClient;
  readonly signOut: () => Promise<void>;
  readonly hardNavigate: () => void;
};

export async function logoutAfterClearingQueryCache(
  input: LogoutAfterClearingQueryCacheInput,
): Promise<void> {
  input.queryClient.clear();
  try {
    await input.signOut();
  } finally {
    input.hardNavigate();
  }
}
