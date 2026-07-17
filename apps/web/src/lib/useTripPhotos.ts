"use client";

import ky from "ky";
import { useQuery } from "@tanstack/react-query";
import type { Photo } from "@/lib/types";
import { useCurrentViewerId } from "@/providers/QueryProvider";
import { parseTripId, photoQueryKey } from "@/lib/workspaceIdentity";
import { parsePhotoResponse, WorkspacePayloadError } from "@/lib/workspacePayload";

export const PHOTOS_QUERY_KEY = photoQueryKey;

function requiredTripId(tripId: string) {
  const parsed = parseTripId(tripId);
  if (parsed === null) {
    throw new WorkspacePayloadError("invalid_payload");
  }
  return parsed;
}

export function useTripPhotos(tripId: string) {
  const viewerId = useCurrentViewerId();
  const typedTripId = requiredTripId(tripId);
  return useQuery<readonly Photo[]>({
    queryKey: PHOTOS_QUERY_KEY(viewerId, typedTripId),
    queryFn: async () => {
      const response = await ky.get(`/api/trips/${typedTripId}/photos`, {
        cache: "no-store",
        headers: { "x-moyeo-viewer-id": viewerId },
        throwHttpErrors: false,
      });
      if (response.status === 401 || response.status === 404) {
        return [];
      }
      if (!response.ok) {
        throw new WorkspacePayloadError("invalid_payload");
      }
      const payload: unknown = await response.json();
      return parsePhotoResponse(payload, viewerId);
    },
  });
}
