"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { parseDeleteEntityFormData } from "@/lib/formData";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import type { PhotoRow } from "@/lib/supabase/database";

class DeleteActionError extends Error {
  constructor(readonly code: string, readonly detail: string) {
    super(`${code}:${detail}`);
    this.name = "DeleteActionError";
  }
}

type DeleteTarget = "places" | "schedules" | "expenses" | "photos";
type PhotoStorageRow = Pick<PhotoRow, "thumbnail_url" | "compressed_url" | "original_url">;

type DeleteConfig = {
  readonly table: DeleteTarget;
  readonly pathSegment: "places" | "schedule" | "expenses" | "photos";
  readonly code: string;
};

async function deleteById(formData: FormData, config: DeleteConfig): Promise<void> {
  const input = parseDeleteEntityFormData(formData);
  const returnPath = `/trips/${input.tripId}/${config.pathSegment}`;
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    redirect(`${returnPath}?demoAction=delete-${config.table}`);
  }
  const { error } = await supabase.from(config.table).delete().eq("id", input.id).eq("trip_id", input.tripId);
  if (error !== null) {
    throw new DeleteActionError(config.code, error.message);
  }
  revalidatePath(returnPath);
  redirect(returnPath);
}

function tripIdFromFormData(formData: FormData): string {
  const tripId = formData.get("tripId");
  if (typeof tripId !== "string" || tripId.trim().length === 0) {
    throw new DeleteActionError("delete_trip_failed", "missing trip id");
  }
  return tripId.trim();
}

function photoStoragePaths(row: PhotoStorageRow): readonly string[] {
  return row.original_url === null
    ? [row.thumbnail_url, row.compressed_url]
    : [row.thumbnail_url, row.compressed_url, row.original_url];
}

export async function deletePlaceAction(formData: FormData): Promise<void> {
  await deleteById(formData, { table: "places", pathSegment: "places", code: "delete_place_failed" });
}

export async function deleteScheduleAction(formData: FormData): Promise<void> {
  await deleteById(formData, { table: "schedules", pathSegment: "schedule", code: "delete_schedule_failed" });
}

export async function deleteExpenseAction(formData: FormData): Promise<void> {
  await deleteById(formData, { table: "expenses", pathSegment: "expenses", code: "delete_expense_failed" });
}

export async function deletePhotoAction(formData: FormData): Promise<void> {
  await deleteById(formData, { table: "photos", pathSegment: "photos", code: "delete_photo_failed" });
}

export async function deleteTripAction(formData: FormData): Promise<void> {
  const tripId = tripIdFromFormData(formData);
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    redirect("/trips?demoAction=delete-trips");
  }

  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError !== null || authData.user === null) {
    redirect(`/login?next=${encodeURIComponent(`/trips/${tripId}`)}`);
  }

  const { data: membership, error: membershipError } = await supabase
    .from("trip_members")
    .select("role")
    .eq("trip_id", tripId)
    .eq("user_id", authData.user.id)
    .eq("status", "accepted")
    .maybeSingle();

  if (membershipError !== null) {
    throw new DeleteActionError("delete_trip_membership_failed", membershipError.message);
  }
  if (membership?.role !== "owner") {
    throw new DeleteActionError("delete_trip_forbidden", "only owner can delete trip");
  }

  const { data: photos, error: photoFetchError } = await supabase
    .from("photos")
    .select("thumbnail_url, compressed_url, original_url")
    .eq("trip_id", tripId);

  if (photoFetchError !== null) {
    throw new DeleteActionError("delete_trip_photos_fetch_failed", photoFetchError.message);
  }

  const storagePaths = [...new Set((photos ?? []).flatMap(photoStoragePaths))];
  if (storagePaths.length > 0) {
    const { error: storageError } = await supabase.storage.from("trip-assets").remove(storagePaths);
    if (storageError !== null) {
      throw new DeleteActionError("delete_trip_storage_failed", storageError.message);
    }
  }

  const { error } = await supabase.from("trips").delete().eq("id", tripId);
  if (error !== null) {
    throw new DeleteActionError("delete_trip_failed", error.message);
  }

  revalidatePath("/trips");
  revalidatePath(`/trips/${tripId}`);
  redirect("/trips");
}
