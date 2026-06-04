"use client";

import { useQuery } from "@tanstack/react-query";
import type { TripWorkspace } from "@/data/tripRepository";

export const WORKSPACE_QUERY_KEY = (tripId: string) =>
  ["tripWorkspace", tripId] as const;

export function useTripWorkspace(tripId: string) {
  return useQuery<TripWorkspace | null>({
    queryKey: WORKSPACE_QUERY_KEY(tripId),
    queryFn: async () => {
      const res = await fetch(`/api/trips/${tripId}/workspace`);
      if (!res.ok) return null;
      return res.json() as Promise<TripWorkspace>;
    },
  });
}
