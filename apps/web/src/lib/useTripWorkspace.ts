"use client";

import ky from "ky";
import { useCallback } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import type { TripWorkspace } from "@/data/tripRepository";
import { useCurrentViewerId } from "@/providers/QueryProvider";
import {
  parseTripId,
  workspaceQueryKey,
} from "@/lib/workspaceIdentity";
import { parseWorkspaceResponse, WorkspacePayloadError } from "@/lib/workspacePayload";

export const WORKSPACE_QUERY_KEY = workspaceQueryKey;

function requiredTripId(tripId: string) {
  const parsed = parseTripId(tripId);
  if (parsed === null) {
    throw new WorkspacePayloadError("invalid_payload");
  }
  return parsed;
}

export function useTripWorkspace(tripId: string) {
  const viewerId = useCurrentViewerId();
  const typedTripId = requiredTripId(tripId);
  return useQuery<TripWorkspace | null>({
    queryKey: WORKSPACE_QUERY_KEY(viewerId, typedTripId),
    queryFn: async () => {
      const response = await ky.get(`/api/trips/${typedTripId}/workspace`, {
        cache: "no-store",
        headers: { "x-moyeo-viewer-id": viewerId },
        throwHttpErrors: false,
      });
      if (response.status === 401 || response.status === 404) {
        return null;
      }
      if (!response.ok) {
        throw new WorkspacePayloadError("invalid_payload");
      }
      const payload: unknown = await response.json();
      return parseWorkspaceResponse(payload, viewerId);
    },
  });
}

export function useInvalidateTripWorkspace(): (tripId: string) => Promise<void> {
  const queryClient = useQueryClient();
  const viewerId = useCurrentViewerId();
  return useCallback(
    async (tripId: string) => {
      await queryClient.invalidateQueries({
        queryKey: WORKSPACE_QUERY_KEY(viewerId, requiredTripId(tripId)),
      });
    },
    [queryClient, viewerId],
  );
}
