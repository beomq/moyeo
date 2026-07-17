import type { SupabaseClient } from "@supabase/supabase-js";
import type { Photo } from "@/lib/types";
import type { Database, PhotoRow } from "@/lib/supabase/database";
import { TripRepositoryError } from "@/data/tripRepositoryError";

type TripSupabaseClient = SupabaseClient<Database>;

export function photoObjectPaths(row: PhotoRow): readonly string[] {
  return [row.thumbnail_url, row.compressed_url, row.original_url].flatMap((path) =>
    path !== null && !path.startsWith("http") && !path.startsWith("/")
      ? [path]
      : [],
  );
}

export function signedUrlFor(
  urls: ReadonlyMap<string, string>,
  objectPath: string,
): string {
  return urls.get(objectPath) ?? objectPath;
}

function resolvePhotoUrl(
  urls: ReadonlyMap<string, string>,
  objectPath: string | null,
): string {
  if (objectPath === null || objectPath.startsWith("http") || objectPath.startsWith("/")) {
    return objectPath ?? "";
  }
  return signedUrlFor(urls, objectPath);
}

export function mapPhoto(
  row: PhotoRow,
  signedUrls: ReadonlyMap<string, string>,
): Photo {
  return {
    id: row.id,
    tripId: row.trip_id,
    ...(row.place_id === null ? {} : { placeId: row.place_id }),
    ...(row.schedule_id === null ? {} : { scheduleId: row.schedule_id }),
    uploadedBy: row.uploaded_by,
    thumbnailUrl: resolvePhotoUrl(signedUrls, row.thumbnail_url),
    compressedUrl: resolvePhotoUrl(signedUrls, row.compressed_url),
    ...(row.original_url === null
      ? {}
      : { originalUrl: resolvePhotoUrl(signedUrls, row.original_url) }),
    ...(row.original_expires_at === null
      ? {}
      : { originalExpiresAt: row.original_expires_at }),
    takenAt: row.taken_at,
    fileSize: row.file_size,
  };
}

export async function createPhotoSignedUrlMap(
  supabase: TripSupabaseClient,
  rows: readonly PhotoRow[],
): Promise<ReadonlyMap<string, string>> {
  const paths = [...new Set(rows.flatMap(photoObjectPaths))];
  if (paths.length === 0) {
    return new Map<string, string>();
  }
  const { data, error } = await supabase.storage
    .from("trip-assets")
    .createSignedUrls(paths, 60 * 60);
  if (error !== null) {
    throw new TripRepositoryError(error.message);
  }
  if (data === null) {
    throw new TripRepositoryError("missing signed storage urls");
  }
  const signedUrls = new Map(
    data.flatMap((item) =>
      item.path === null || item.signedUrl === null
        ? []
        : [[item.path, item.signedUrl] as const],
    ),
  );
  const missingPath = paths.find((path) => !signedUrls.has(path));
  if (missingPath !== undefined) {
    throw new TripRepositoryError(`missing signed url for ${missingPath}`);
  }
  return signedUrls;
}
