"use client";

import { useQuery } from "@tanstack/react-query";
import type { Photo } from "@/lib/types";

export const PHOTOS_QUERY_KEY = (tripId: string) =>
  ["tripPhotos", tripId] as const;

export function useTripPhotos(tripId: string) {
  return useQuery<readonly Photo[]>({
    queryKey: PHOTOS_QUERY_KEY(tripId),
    queryFn: async () => {
      if (typeof window === "undefined") return [];
      const res = await fetch(`/api/trips/${tripId}/photos`);
      if (!res.ok) return [];
      return res.json() as Promise<readonly Photo[]>;
    },
  });
}
