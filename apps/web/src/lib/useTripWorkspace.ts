"use client";

import { useQuery } from "@tanstack/react-query";
import type { TripWorkspace } from "@/data/tripRepository";

export const WORKSPACE_QUERY_KEY = (tripId: string) =>
  ["tripWorkspace", tripId] as const;

export function useTripWorkspace(tripId: string) {
  return useQuery<TripWorkspace | null>({
    queryKey: WORKSPACE_QUERY_KEY(tripId),
    queryFn: async () => {
      // queryFn은 클라이언트에서만 실행 (서버에서는 HydrationBoundary가 데이터를 주입)
      if (typeof window === "undefined") return null;
      const res = await fetch(`/api/trips/${tripId}/workspace`);
      if (!res.ok) return null;
      return res.json() as Promise<TripWorkspace>;
    },
  });
}
