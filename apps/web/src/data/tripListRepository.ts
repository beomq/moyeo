import { createSupabaseServerClient } from "@/lib/supabase/server";
import { tripAssetPaths, mapTrip } from "@/data/tripWorkspaceMappers";
import { TripRepositoryError } from "@/data/tripRepositoryError";
import { parseViewerId } from "@/lib/workspaceIdentity";
import type { Trip } from "@/lib/types";
import type { TripRow } from "@/lib/supabase/database";
import type { ViewerId } from "@/lib/workspaceIdentity";

async function requireRows<T>(
  promise: PromiseLike<{
    readonly data: T | null;
    readonly error: { readonly message: string } | null;
  }>,
): Promise<T> {
  const { data, error } = await promise;
  if (error !== null) {
    throw new TripRepositoryError(error.message);
  }
  if (data === null) {
    throw new TripRepositoryError("missing data");
  }
  return data;
}

export async function listTrips(viewerId: ViewerId): Promise<readonly Trip[]> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return [];
  }
  const { data: authData, error: authError } = await supabase.auth.getUser();
  const authenticatedViewerId =
    authError === null ? parseViewerId(authData.user?.id) : null;
  if (authenticatedViewerId !== viewerId) {
    return [];
  }
  const memberships = await requireRows(
    supabase
      .from("trip_members")
      .select("trip_id")
      .eq("user_id", viewerId)
      .eq("status", "accepted"),
  );
  const tripIds = memberships.map((membership) => membership.trip_id);
  if (tripIds.length === 0) {
    return [];
  }
  const rows = await requireRows(
    supabase.from("trips").select("*").in("id", tripIds).order("start_date"),
  );
  const coverPaths = [...new Set(rows.flatMap((row) => tripAssetPaths(row, [])))];
  if (coverPaths.length === 0) {
    return rows.map((row) => mapTrip(row));
  }
  const { data, error } = await supabase.storage
    .from("trip-assets")
    .createSignedUrls(coverPaths, 60 * 60 * 24);
  if (error !== null || data === null) {
    throw new TripRepositoryError(error?.message ?? "missing signed storage urls");
  }
  const signedUrls = new Map(
    data.flatMap((item) =>
      item.path === null || item.signedUrl === null
        ? []
        : [[item.path, item.signedUrl] as const],
    ),
  );
  return rows.map((row) => mapTrip(row, signedUrls));
}
