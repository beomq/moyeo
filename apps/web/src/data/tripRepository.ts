import { cache } from "react";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { visibleExpensesForViewer } from "@/lib/expensePrivacy";
import { signAvatarUrlMap } from "@/lib/supabase/avatar";
import { mapExpenseRow } from "@/data/expenseMapper";
import {
  createPhotoSignedUrlMap,
  mapPhoto,
  photoObjectPaths,
  signedUrlFor,
} from "@/data/tripPhotoStorage";
import { TripRepositoryError } from "@/data/tripRepositoryError";
import {
  mapMember,
  mapPlace,
  mapSchedule,
  mapScheduleVote,
  mapTrip,
  tripAssetPaths,
} from "@/data/tripWorkspaceMappers";
import { parseViewerId } from "@/lib/workspaceIdentity";
import type {
  Expense,
  Photo,
  Place,
  ScheduleItem,
  ScheduleVote,
  Trip,
  TripMember,
} from "@/lib/types";
import type {
  Database,
  ExpenseRow,
  PhotoRow,
  PlaceRow,
  ScheduleRow,
  ScheduleVoteRow,
  TripMemberRow,
  TripRow,
} from "@/lib/supabase/database";
import type { ViewerId, TripId } from "@/lib/workspaceIdentity";

export type TripWorkspace = {
  readonly source: "supabase";
  readonly viewerId: ViewerId;
  readonly trip: Trip;
  readonly members: readonly TripMember[];
  readonly places: readonly Place[];
  readonly schedules: readonly ScheduleItem[];
  readonly expenses: readonly Expense[];
  readonly photos: readonly Photo[];
  readonly scheduleVotes: readonly ScheduleVote[];
};

export { TripRepositoryError, photoObjectPaths, signedUrlFor };

async function requireData<T>(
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

export async function getAuthenticatedViewerId(): Promise<ViewerId | null> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return null;
  }
  const { data, error } = await supabase.auth.getUser();
  return error === null ? parseViewerId(data.user?.id) : null;
}

async function signTripAssets(
  trip: TripRow,
  places: readonly PlaceRow[],
): Promise<ReadonlyMap<string, string>> {
  const paths = [...new Set(tripAssetPaths(trip, places))];
  if (paths.length === 0) {
    return new Map<string, string>();
  }
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new TripRepositoryError("missing supabase client");
  }
  const { data, error } = await supabase.storage
    .from("trip-assets")
    .createSignedUrls(paths, 60 * 60 * 24);
  if (error !== null || data === null) {
    throw new TripRepositoryError(error?.message ?? "missing signed storage urls");
  }
  return new Map(
    data.flatMap((item) =>
      item.path === null || item.signedUrl === null
        ? []
        : [[item.path, item.signedUrl] as const],
    ),
  );
}

export const getTripWorkspace = cache(
  async (
    viewerId: ViewerId,
    tripId: TripId,
    includePhotos = true,
  ): Promise<TripWorkspace | null> => {
    const supabase = await createSupabaseServerClient();
    if (supabase === null) {
      return null;
    }
    const { data: authData, error: authError } = await supabase.auth.getUser();
    const authenticatedViewerId =
      authError === null ? parseViewerId(authData.user?.id) : null;
    if (authenticatedViewerId !== viewerId) {
      return null;
    }
    const photoQuery = includePhotos
      ? requireData(
          supabase.from("photos").select("*").eq("trip_id", tripId).order("taken_at"),
        )
      : Promise.resolve<readonly PhotoRow[]>([]);
    const [trip, members, places, schedules, expenses, photoRows, scheduleVotes] =
      await Promise.all([
        requireData<TripRow>(supabase.from("trips").select("*").eq("id", tripId).maybeSingle()),
        requireData<readonly TripMemberRow[]>(
          supabase
            .from("trip_members")
            .select("*, profiles(name, email, avatar_url)")
            .eq("trip_id", tripId)
            .eq("status", "accepted"),
        ),
        requireData<readonly PlaceRow[]>(
          supabase.from("places").select("*").eq("trip_id", tripId).order("created_at"),
        ),
        requireData<readonly ScheduleRow[]>(
          supabase.from("schedules").select("*").eq("trip_id", tripId).order("sort_order"),
        ),
        requireData<readonly ExpenseRow[]>(
          supabase
            .from("expenses")
            .select("*, expense_participants(*)")
            .eq("trip_id", tripId)
            .order("expense_date"),
        ),
        photoQuery,
        requireData<readonly ScheduleVoteRow[]>(
          supabase.from("schedule_votes").select("*").eq("trip_id", tripId),
        ),
      ]);
    const avatarPaths = members.flatMap((member) =>
      member.profiles?.avatar_url === null || member.profiles?.avatar_url === undefined
        ? []
        : [member.profiles.avatar_url],
    );
    const [photoSignedUrls, avatarSignedUrls, assetSignedUrls] = await Promise.all([
      includePhotos
        ? createPhotoSignedUrlMap(supabase, photoRows)
        : Promise.resolve(new Map<string, string>()),
      signAvatarUrlMap(supabase, avatarPaths),
      signTripAssets(trip, places),
    ]);
    const visibleExpenses = visibleExpensesForViewer(
      expenses.map(mapExpenseRow),
      viewerId,
    );
    return {
      source: "supabase",
      viewerId,
      trip: mapTrip(trip, assetSignedUrls),
      members: members.map((member) => mapMember(member, avatarSignedUrls)),
      places: places.map((place) => mapPlace(place, assetSignedUrls)),
      schedules: schedules.map(mapSchedule),
      expenses: visibleExpenses,
      photos: includePhotos ? photoRows.map((photo) => mapPhoto(photo, photoSignedUrls)) : [],
      scheduleVotes: scheduleVotes.map(mapScheduleVote),
    };
  },
);
