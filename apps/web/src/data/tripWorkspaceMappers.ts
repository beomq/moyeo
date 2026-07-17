import { z } from "zod";
import { normalizeAvatarPath } from "@/lib/supabase/avatar";
import { normalizeScheduleStatus } from "@/lib/scheduleWishlist";
import type {
  Photo,
  Place,
  ScheduleItem,
  ScheduleVote,
  Trip,
  TripMember,
} from "@/lib/types";
import type {
  PlaceRow,
  ScheduleRow,
  ScheduleVoteRow,
  TripMemberRow,
  TripRow,
} from "@/lib/supabase/database";

const jsonRecordSchema = z.record(z.string(), z.unknown());

function parseJsonRecord(value: string): Readonly<Record<string, unknown>> | null {
  if (!value.startsWith("{") || !value.endsWith("}")) {
    return null;
  }
  try {
    const parsed = jsonRecordSchema.safeParse(JSON.parse(value));
    return parsed.success ? parsed.data : null;
  } catch (error) {
    if (error instanceof SyntaxError) {
      return null;
    }
    throw error;
  }
}

function isSignableStoragePath(value: string): boolean {
  return !value.startsWith("http") && !value.startsWith("/");
}

function tripCoverPath(row: TripRow): string | null {
  const metadata = parseJsonRecord(row.description ?? "");
  const coverImageUrl = metadata?.["coverImageUrl"];
  return typeof coverImageUrl === "string" && isSignableStoragePath(coverImageUrl)
    ? coverImageUrl
    : null;
}

export function mapTrip(row: TripRow, signedUrls?: ReadonlyMap<string, string>): Trip {
  const metadata = parseJsonRecord(row.description ?? "");
  const coverImageUrl = metadata?.["coverImageUrl"];
  const signedCoverUrl =
    typeof coverImageUrl === "string" && signedUrls !== undefined
      ? signedUrls.get(coverImageUrl)
      : undefined;
  const description =
    metadata !== null && signedCoverUrl !== undefined
      ? JSON.stringify({ ...metadata, coverImageUrl: signedCoverUrl })
      : row.description ?? "";
  return {
    id: row.id,
    title: row.title,
    startDate: row.start_date,
    endDate: row.end_date,
    description,
    baseCurrency: row.base_currency,
    ...(row.gphotos_album_url === null
      ? {}
      : { gphotosAlbumUrl: row.gphotos_album_url }),
  };
}

export function mapMember(
  row: TripMemberRow,
  signedAvatarUrls?: ReadonlyMap<string, string>,
): TripMember {
  const rawAvatarUrl = row.profiles?.avatar_url;
  const normalizedPath = rawAvatarUrl ? normalizeAvatarPath(rawAvatarUrl) : null;
  const signedUrl =
    normalizedPath !== null && signedAvatarUrls !== undefined
      ? signedAvatarUrls.get(normalizedPath)
      : undefined;
  const avatarUrl = signedUrl ?? rawAvatarUrl ?? undefined;
  return {
    id: row.user_id,
    name: row.profiles?.name ?? row.profiles?.email ?? "여행 멤버",
    ...(avatarUrl === undefined ? {} : { avatarUrl }),
    role: row.role,
    status: row.status,
    uploadCount: 0,
  };
}

export function mapPlace(
  row: PlaceRow,
  signedUrls?: ReadonlyMap<string, string>,
): Place {
  const rawMemo = row.memo ?? "";
  const match = rawMemo.match(/^\[coverImage: ([^\]]+)\]/u);
  const coverPath = match?.[1];
  const signedCoverUrl =
    coverPath !== undefined && signedUrls !== undefined
      ? signedUrls.get(coverPath)
      : undefined;
  const memo =
    signedCoverUrl === undefined
      ? rawMemo
      : rawMemo.replace(/^\[coverImage: [^\]]+\]/u, `[coverImage: ${signedCoverUrl}]`);
  return {
    id: row.id,
    tripId: row.trip_id,
    name: row.name,
    address: row.address ?? "",
    lat: row.lat,
    lng: row.lng,
    category: row.category,
    memo,
    review: row.review ?? "",
    isWishlist: row.is_wishlist,
  };
}

export function mapSchedule(row: ScheduleRow): ScheduleItem {
  return {
    id: row.id,
    tripId: row.trip_id,
    ...(row.place_id === null ? {} : { placeId: row.place_id }),
    title: row.title,
    description: row.description ?? "",
    startAt: row.start_at,
    endAt: row.end_at ?? row.start_at,
    sortOrder: row.sort_order,
    createdBy: row.created_by,
    status: normalizeScheduleStatus(row.status),
  };
}

export function mapScheduleVote(row: ScheduleVoteRow): ScheduleVote {
  return {
    id: row.id,
    tripId: row.trip_id,
    scheduleId: row.schedule_id,
    userId: row.user_id,
    vote: row.vote,
    createdAt: row.created_at,
  };
}

export function tripAssetPaths(
  trip: TripRow,
  places: readonly PlaceRow[],
): readonly string[] {
  const placePaths = places.flatMap((place) => {
    const match = (place.memo ?? "").match(/^\[coverImage: ([^\]]+)\]/u);
    const path = match?.[1];
    return path !== undefined && isSignableStoragePath(path) ? [path] : [];
  });
  const coverPath = tripCoverPath(trip);
  return coverPath === null ? placePaths : [...placePaths, coverPath];
}
