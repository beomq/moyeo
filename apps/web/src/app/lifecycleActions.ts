"use server";

import type { SupabaseClient } from "@supabase/supabase-js";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { parseTripDeletionFormData } from "@/lib/formData";
import { lifecycleCompletedResponseSchema } from "@/lib/lifecycleResponse";
import type { Database } from "@/lib/supabase/database";
import { createSupabaseServerClient } from "@/lib/supabase/server";

type LifecycleCommand =
  | {
      readonly action: "delete_trip";
      readonly tripId: string;
      readonly idempotencyKey: string;
    }
  | { readonly action: "erase_account" };

type AccountWithdrawalResult =
  | { readonly success: true }
  | { readonly success: false; readonly error: string };

class LifecycleActionError extends Error {
  constructor(readonly code: "delete_trip_failed") {
    super(code);
    this.name = "LifecycleActionError";
  }
}

const withdrawalFailure: AccountWithdrawalResult = {
  success: false,
  error: "회원 탈퇴를 완료하지 못했습니다. 잠시 후 다시 시도해 주세요."
};

async function lifecycleCompleted(
  supabase: SupabaseClient<Database>,
  command: LifecycleCommand,
): Promise<boolean> {
  const { data, error } = await supabase.functions.invoke<unknown>(
    "delete-trip-private",
    { body: command },
  );
  return error === null && lifecycleCompletedResponseSchema.safeParse(data).success;
}

async function requireAuthenticatedLifecycleClient(returnPath: string) {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    redirect(`/login?next=${encodeURIComponent(returnPath)}`);
  }
  const { data, error } = await supabase.auth.getUser();
  if (error !== null || data.user === null) {
    redirect(`/login?next=${encodeURIComponent(returnPath)}`);
  }
  return supabase;
}

export async function deleteTripAction(formData: FormData): Promise<void> {
  const { tripId } = parseTripDeletionFormData(formData);
  const supabase = await requireAuthenticatedLifecycleClient(`/trips/${tripId}`);
  const completed = await lifecycleCompleted(supabase, {
    action: "delete_trip",
    tripId,
    idempotencyKey: tripId
  });
  if (!completed) {
    throw new LifecycleActionError("delete_trip_failed");
  }
  revalidatePath("/trips");
  revalidatePath(`/trips/${tripId}`);
  revalidatePath("/", "layout");
  redirect("/trips");
}

export async function withdrawUserAction(): Promise<AccountWithdrawalResult> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) return withdrawalFailure;

  const { data, error } = await supabase.auth.getUser();
  if (error !== null || data.user === null) return withdrawalFailure;

  const completed = await lifecycleCompleted(supabase, { action: "erase_account" });
  if (!completed) return withdrawalFailure;

  await supabase.auth.signOut();
  revalidatePath("/trips");
  revalidatePath("/", "layout");
  return { success: true };
}
