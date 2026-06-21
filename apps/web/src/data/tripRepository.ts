import { cache } from "react";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { normalizeAvatarPath, signAvatarUrlMap } from "@/lib/supabase/avatar";
import { normalizeScheduleStatus } from "@/lib/scheduleWishlist";
import type { Expense, Photo, Place, ScheduleItem, ScheduleVote, Trip, TripMember } from "@/lib/types";
import type { Database, ExpenseRow, PhotoRow, PlaceRow, ScheduleRow, ScheduleVoteRow, TripMemberRow, TripRow } from "@/lib/supabase/database";
import type { SupabaseClient } from "@supabase/supabase-js";

export type TripWorkspace = {
  readonly source: "supabase";
  readonly trip: Trip;
  readonly members: readonly TripMember[];
  readonly places: readonly Place[];
  readonly schedules: readonly ScheduleItem[];
  readonly expenses: readonly Expense[];
  readonly photos: readonly Photo[];
  readonly scheduleVotes: readonly ScheduleVote[];
};

export class TripRepositoryError extends Error {
  constructor(readonly causeMessage: string) {
    super(`Trip repository failed: ${causeMessage}`);
    this.name = "TripRepositoryError";
  }
}

function mapTrip(row: TripRow, signedUrls?: ReadonlyMap<string, string>): Trip {
  let description = row.description ?? "";
  try {
    if (description.startsWith("{")) {
      const parsed = JSON.parse(description);
      if (parsed.coverImageUrl && !parsed.coverImageUrl.startsWith("http") && signedUrls) {
        const signedUrl = signedUrls.get(parsed.coverImageUrl);
        if (signedUrl) {
          parsed.coverImageUrl = signedUrl;
          description = JSON.stringify(parsed);
        }
      }
    }
  } catch {}

  return {
    id: row.id,
    title: row.title,
    startDate: row.start_date,
    endDate: row.end_date,
    description: description,
    baseCurrency: row.base_currency,
    ...(row.gphotos_album_url === null ? {} : { gphotosAlbumUrl: row.gphotos_album_url })
  };
}

function mapMember(row: TripMemberRow, signedAvatarUrls?: ReadonlyMap<string, string>): TripMember {
  const rawAvatarUrl = row.profiles?.avatar_url;
  const normalizedPath = rawAvatarUrl ? normalizeAvatarPath(rawAvatarUrl) : null;
  const signedUrl = (normalizedPath && signedAvatarUrls) ? signedAvatarUrls.get(normalizedPath) : null;
  const avatarUrl = signedUrl || rawAvatarUrl || undefined;

  return {
    id: row.user_id,
    name: row.profiles?.name ?? row.profiles?.email ?? "여행 멤버",
    ...(avatarUrl ? { avatarUrl } : {}),
    role: row.role,
    status: row.status,
    uploadCount: 0
  };
}

function mapPlace(row: PlaceRow, signedUrls?: ReadonlyMap<string, string>): Place {
  let memo = row.memo ?? "";
  if (memo.startsWith("[coverImage:") && signedUrls) {
    const match = memo.match(/^\[coverImage: ([^\]]+)\]/);
    if (match) {
      const path = match[1];
      if (path) {
        const signedUrl = signedUrls.get(path);
        if (signedUrl) {
          memo = memo.replace(/^\[coverImage: [^\]]+\]/, `[coverImage: ${signedUrl}]`);
        }
      }
    }
  }

  return {
    id: row.id,
    tripId: row.trip_id,
    name: row.name,
    address: row.address ?? "",
    lat: row.lat,
    lng: row.lng,
    category: row.category,
    memo: memo,
    review: row.review ?? "",
    isWishlist: row.is_wishlist
  };
}

function mapSchedule(row: ScheduleRow): ScheduleItem {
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
    status: normalizeScheduleStatus(row.status)
  };
}

function mapScheduleVote(row: ScheduleVoteRow): ScheduleVote {
  return {
    id: row.id,
    tripId: row.trip_id,
    scheduleId: row.schedule_id,
    userId: row.user_id,
    vote: row.vote,
    createdAt: row.created_at
  };
}

function mapExpense(row: ExpenseRow): Expense {
  let note = row.memo ?? "";
  let payerType: "shared" | "individual" = "individual";
  let payMethod: "cash" | "card" = "card";
  let isDeposit = false;
  try {
    if (row.memo && row.memo.startsWith("{") && row.memo.endsWith("}")) {
      const parsed = JSON.parse(row.memo);
      note = parsed.note ?? "";
      payerType = parsed.payerType ?? "individual";
      payMethod = parsed.payMethod ?? "card";
      isDeposit = parsed.isDeposit ?? false;
    }
  } catch {}

  return {
    id: row.id,
    tripId: row.trip_id,
    ...(row.schedule_id === null ? {} : { scheduleId: row.schedule_id }),
    title: row.title,
    totalAmount: row.total_amount,
    currency: row.currency,
    fxRate: row.fx_rate,
    amountBase: row.amount_base,
    paidBy: row.paid_by,
    splitType: row.split_type,
    expenseDate: row.expense_date,
    participants: (row.expense_participants ?? []).map((participant) => ({
      userId: participant.user_id,
      amount: participant.amount,
      isSettled: participant.is_settled
    })),
    memo: note,
    payerType,
    payMethod,
    isDeposit,
    settlementStatus: normalizeSettlementStatus(row.settlement_status),
    usageType: normalizeExpenseUsageType(row.usage_type)
  };
}

function normalizeSettlementStatus(value: string | null | undefined): NonNullable<Expense["settlementStatus"]> {
  return value === "unsettled" || value === "settled" ? value : "unsplit";
}

function normalizeExpenseUsageType(value: string | null | undefined): NonNullable<Expense["usageType"]> {
  return value === "individual" ? "individual" : "shared";
}

type TripSupabaseClient = SupabaseClient<Database>;

export function photoObjectPaths(row: PhotoRow): readonly string[] {
  const paths: string[] = [];
  [row.thumbnail_url, row.compressed_url, row.original_url].forEach((p) => {
    if (p && !p.startsWith("http") && !p.startsWith("/")) {
      paths.push(p);
    }
  });
  return paths;
}

export function signedUrlFor(urls: ReadonlyMap<string, string>, objectPath: string): string {
  return urls.get(objectPath) ?? objectPath;
}

function resolvePhotoUrl(urls: ReadonlyMap<string, string>, objectPath: string | null): string {
  if (objectPath === null) return "";
  if (objectPath.startsWith("http") || objectPath.startsWith("/")) {
    return objectPath;
  }
  return urls.get(objectPath) ?? objectPath;
}

function mapPhoto(row: PhotoRow, signedUrls: ReadonlyMap<string, string>): Photo {
  return {
    id: row.id,
    tripId: row.trip_id,
    ...(row.place_id === null ? {} : { placeId: row.place_id }),
    ...(row.schedule_id === null ? {} : { scheduleId: row.schedule_id }),
    uploadedBy: row.uploaded_by,
    thumbnailUrl: resolvePhotoUrl(signedUrls, row.thumbnail_url),
    compressedUrl: resolvePhotoUrl(signedUrls, row.compressed_url),
    ...(row.original_url === null ? {} : { originalUrl: resolvePhotoUrl(signedUrls, row.original_url) }),
    ...(row.original_expires_at === null ? {} : { originalExpiresAt: row.original_expires_at }),
    takenAt: row.taken_at,
    fileSize: row.file_size
  };
}

async function createPhotoSignedUrlMap(supabase: TripSupabaseClient, rows: readonly PhotoRow[]): Promise<ReadonlyMap<string, string>> {
  const paths = [...new Set(rows.flatMap(photoObjectPaths))];
  if (paths.length === 0) {
    return new Map<string, string>();
  }
  const { data, error } = await supabase.storage.from("trip-assets").createSignedUrls(paths, 60 * 60);
  if (error !== null) {
    throw new TripRepositoryError(error.message);
  }
  if (data === null) {
    throw new TripRepositoryError("missing signed storage urls");
  }
  const signedUrls = new Map(data.flatMap((item) => (item.path === null || item.signedUrl === null ? [] : [[item.path, item.signedUrl] as const])));
  const missingPath = paths.find((path) => !signedUrls.has(path));
  if (missingPath !== undefined) {
    throw new TripRepositoryError(`missing signed url for ${missingPath}`);
  }
  return signedUrls;
}

async function requireData<T>(promise: PromiseLike<{ readonly data: T | null; readonly error: { readonly message: string } | null }>): Promise<T> {
  const { data, error } = await promise;
  if (error !== null) {
    throw new TripRepositoryError(error.message);
  }
  if (data === null) {
    throw new TripRepositoryError("missing data");
  }
  return data;
}

export const getTripWorkspace = cache(async (
  tripId: string,
  options: { includePhotos?: boolean } = {}
): Promise<TripWorkspace | null> => {
  const { includePhotos = true } = options;
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return null;
  }

  const photoQuery = includePhotos
    ? requireData(supabase.from("photos").select("*").eq("trip_id", tripId).order("taken_at"))
    : Promise.resolve<readonly PhotoRow[]>([]);

  const [trip, members, places, schedules, expenses, photoRows, scheduleVotesRows] = await Promise.all([
    requireData<TripRow>(supabase.from("trips").select("*").eq("id", tripId).maybeSingle()),
    requireData(supabase.from("trip_members").select("*, profiles(name, email, avatar_url)").eq("trip_id", tripId).eq("status", "accepted")),
    requireData(supabase.from("places").select("*").eq("trip_id", tripId).order("created_at")),
    requireData(supabase.from("schedules").select("*").eq("trip_id", tripId).order("sort_order")),
    requireData(supabase.from("expenses").select("*, expense_participants(*)").eq("trip_id", tripId).order("expense_date")),
    photoQuery,
    requireData(supabase.from("schedule_votes").select("*").eq("trip_id", tripId))
  ]);

  const avatarUrls = members.map((m) => m.profiles?.avatar_url).filter((url): url is string => !!url);

  // Extract place cover image paths and trip cover image path for signing
  const placeCoverPaths: string[] = [];
  places.forEach((p) => {
    if (p.memo && p.memo.startsWith("[coverImage:")) {
      const match = p.memo.match(/^\[coverImage: ([^\]]+)\]/);
      if (match) {
        const path = match[1];
        // http(외부 URL)나 / (앱 내부 프록시 경로, 예: /api/places/photo)는 이미 완성된 표시용 URL이므로 storage signing 대상에서 제외한다.
        if (path && !path.startsWith("http") && !path.startsWith("/")) {
          placeCoverPaths.push(path);
        }
      }
    }
  });

  const tripCoverPaths: string[] = [];
  try {
    if (trip.description && trip.description.startsWith("{")) {
      const parsed = JSON.parse(trip.description);
      if (parsed.coverImageUrl && !parsed.coverImageUrl.startsWith("http")) {
        tripCoverPaths.push(parsed.coverImageUrl);
      }
    }
  } catch {}

  const assetPathsToSign = [...placeCoverPaths, ...tripCoverPaths];

  const [photoSignedUrls, avatarSignedUrls, assetSignedUrls] = await Promise.all([
    includePhotos ? createPhotoSignedUrlMap(supabase, photoRows) : Promise.resolve(new Map<string, string>()),
    signAvatarUrlMap(supabase, avatarUrls),
    (async () => {
      const urlMap = new Map<string, string>();
      if (assetPathsToSign.length === 0) return urlMap;
      const { data, error } = await supabase.storage.from("trip-assets").createSignedUrls(assetPathsToSign, 60 * 60 * 24); // 24 hours
      if (error === null && data !== null) {
        data.forEach((item) => {
          if (item.path !== null && item.signedUrl !== null) {
            urlMap.set(item.path, item.signedUrl);
          }
        });
      }
      return urlMap;
    })()
  ]);

  return {
    source: "supabase",
    trip: mapTrip(trip, assetSignedUrls),
    members: members.map((m) => mapMember(m, avatarSignedUrls)),
    places: places.map((p) => mapPlace(p, assetSignedUrls)),
    schedules: schedules.map(mapSchedule),
    expenses: expenses.map(mapExpense),
    photos: includePhotos ? photoRows.map((photo) => mapPhoto(photo, photoSignedUrls)) : [],
    scheduleVotes: scheduleVotesRows.map(mapScheduleVote)
  };
});

export async function listTrips(): Promise<readonly Trip[]> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return [];
  }

  // RLS에만 의존하지 않고, 현재 사용자가 'accepted' 멤버인 여행만 명시적으로 조회한다.
  // (RLS가 느슨하거나 미적용이어도 남의 여행이 노출되지 않도록 방어)
  const { data: authData } = await supabase.auth.getUser();
  const userId = authData.user?.id;
  if (!userId) {
    return [];
  }

  const { data: memberships, error: membershipError } = await supabase
    .from("trip_members")
    .select("trip_id")
    .eq("user_id", userId)
    .eq("status", "accepted");
  if (membershipError !== null) {
    throw membershipError;
  }
  const tripIds = (memberships ?? [])
    .map((m) => m.trip_id)
    .filter((id): id is string => typeof id === "string");
  if (tripIds.length === 0) {
    return [];
  }

  const rows = await requireData(supabase.from("trips").select("*").in("id", tripIds).order("start_date"));
  
  // Extract cover image paths for all trips to sign in batch
  const coverPaths: string[] = [];
  rows.forEach((row) => {
    try {
      if (row.description && row.description.startsWith("{")) {
        const parsed = JSON.parse(row.description);
        if (parsed.coverImageUrl && !parsed.coverImageUrl.startsWith("http")) {
          coverPaths.push(parsed.coverImageUrl);
        }
      }
    } catch {}
  });

  let coverSignedUrls = new Map<string, string>();
  if (coverPaths.length > 0) {
    const { data, error } = await supabase.storage.from("trip-assets").createSignedUrls(coverPaths, 60 * 60 * 24);
    if (error === null && data !== null) {
      data.forEach((item) => {
        if (item.path !== null && item.signedUrl !== null) {
          coverSignedUrls.set(item.path, item.signedUrl);
        }
      });
    }
  }

  return rows.map((row) => mapTrip(row, coverSignedUrls));
}
