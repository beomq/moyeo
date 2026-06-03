"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { parseDeleteEntityFormData } from "@/lib/formData";
import { createSupabaseServerClient } from "@/lib/supabase/server";

class DeleteActionError extends Error {
  constructor(readonly code: string, readonly detail: string) {
    super(`${code}:${detail}`);
    this.name = "DeleteActionError";
  }
}

type DeleteTarget = "places" | "schedules" | "expenses" | "photos";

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
