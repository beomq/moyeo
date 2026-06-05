"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { parseDeleteEntityFormData } from "@/lib/formData";
import { createSupabaseServerClient, createSupabaseAdminClient } from "@/lib/supabase/server";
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
    redirect(`/login?next=${encodeURIComponent(returnPath)}`);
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
  const input = parseDeleteEntityFormData(formData);
  const returnPath = `/trips/${input.tripId}/schedule`;
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    redirect(`/login?next=${encodeURIComponent(returnPath)}`);
  }

  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError !== null || authData.user === null) {
    redirect(`/login?next=${encodeURIComponent(returnPath)}`);
  }
  const userId = authData.user.id;

  const { data: schedule, error: scheduleError } = await supabase
    .from("schedules")
    .select("created_by")
    .eq("id", input.id)
    .single();

  if (scheduleError !== null || !schedule) {
    throw new DeleteActionError("delete_schedule_failed", "일정을 찾을 수 없습니다.");
  }

  const { data: membership, error: membershipError } = await supabase
    .from("trip_members")
    .select("role")
    .eq("trip_id", input.tripId)
    .eq("user_id", userId)
    .eq("status", "accepted")
    .maybeSingle();

  if (membershipError !== null) {
    throw new DeleteActionError("delete_schedule_membership_failed", membershipError.message);
  }

  const isOwner = membership?.role === "owner";
  const isCreator = schedule.created_by === userId;

  if (!isOwner && !isCreator) {
    throw new DeleteActionError("delete_schedule_forbidden", "일정 작성자 또는 방장만 삭제할 수 있습니다.");
  }

  const { error } = await supabase.from("schedules").delete().eq("id", input.id).eq("trip_id", input.tripId);
  if (error !== null) {
    throw new DeleteActionError("delete_schedule_failed", error.message);
  }
  revalidatePath(returnPath);
  redirect(returnPath);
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
    redirect(`/login?next=${encodeURIComponent(`/trips/${tripId}`)}`);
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
  revalidatePath("/", "layout");
  redirect("/trips");
}

export async function leaveTripAction(formData: FormData): Promise<void> {
  const tripId = formData.get("tripId") as string;
  const deleteMyData = formData.get("deleteMyData") === "true";

  if (!tripId || tripId.trim().length === 0) {
    throw new DeleteActionError("leave_trip_failed", "missing trip id");
  }

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    redirect(`/login?next=${encodeURIComponent(`/trips/${tripId}`)}`);
  }

  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError !== null || authData.user === null) {
    redirect(`/login?next=${encodeURIComponent(`/trips/${tripId}`)}`);
  }
  const userId = authData.user.id;

  // 1. 멤버 권한 및 상태 체크
  const { data: membership, error: membershipError } = await supabase
    .from("trip_members")
    .select("role")
    .eq("trip_id", tripId)
    .eq("user_id", userId)
    .eq("status", "accepted")
    .maybeSingle();

  if (membershipError !== null) {
    throw new DeleteActionError("leave_trip_failed", membershipError.message);
  }
  if (!membership) {
    throw new DeleteActionError("leave_trip_failed", "Not a member of this trip");
  }
  if (membership.role === "owner") {
    throw new DeleteActionError("leave_trip_failed", "방장은 여행을 나갈 수 없습니다. 방을 삭제하거나 관리자를 변경해 주세요.");
  }

  // 2. 만약 데이터를 삭제하도록 선택한 경우
  if (deleteMyData) {
    // 2-1. 본인의 사진 데이터 및 스토리지 파일 삭제
    const { data: photos, error: photoFetchError } = await supabase
      .from("photos")
      .select("id, thumbnail_url, compressed_url, original_url")
      .eq("trip_id", tripId)
      .eq("uploaded_by", userId);

    if (photoFetchError !== null) {
      throw new DeleteActionError("leave_trip_failed", photoFetchError.message);
    }

    if (photos && photos.length > 0) {
      const storagePaths = [...new Set(photos.flatMap(photoStoragePaths))];
      if (storagePaths.length > 0) {
        await supabase.storage.from("trip-assets").remove(storagePaths);
      }
      const photoIds = photos.map(p => p.id);
      await supabase.from("photos").delete().in("id", photoIds);
    }

    // 2-2. 본인의 경비 데이터 삭제 (내가 등록했거나 내가 결제한 경비)
    const { error: expenseDeleteError } = await supabase
      .from("expenses")
      .delete()
      .eq("trip_id", tripId)
      .or(`created_by.eq.${userId},paid_by.eq.${userId}`);

    if (expenseDeleteError !== null) {
      throw new DeleteActionError("leave_trip_failed", expenseDeleteError.message);
    }

    // 2-3. 본인의 일정 데이터 삭제
    const { error: scheduleDeleteError } = await supabase
      .from("schedules")
      .delete()
      .eq("trip_id", tripId)
      .eq("created_by", userId);

    if (scheduleDeleteError !== null) {
      throw new DeleteActionError("leave_trip_failed", scheduleDeleteError.message);
    }

    // 2-4. 본인의 장소 데이터 삭제
    const { error: placeDeleteError } = await supabase
      .from("places")
      .delete()
      .eq("trip_id", tripId)
      .eq("created_by", userId);

    if (placeDeleteError !== null) {
      throw new DeleteActionError("leave_trip_failed", placeDeleteError.message);
    }
  }

  // 3. 멤버십 삭제 (탈퇴)
  const { error: memberDeleteError } = await supabase
    .from("trip_members")
    .delete()
    .eq("trip_id", tripId)
    .eq("user_id", userId);

  if (memberDeleteError !== null) {
    throw new DeleteActionError("leave_trip_failed", memberDeleteError.message);
  }

  revalidatePath("/trips");
  revalidatePath(`/trips/${tripId}`);
  revalidatePath("/", "layout");
  redirect("/trips");
}

export async function withdrawUserAction(): Promise<void> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    redirect("/login");
  }

  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError !== null || authData.user === null) {
    redirect("/login");
  }
  const userId = authData.user.id;

  // 1. 사용자가 참여 중인 모든 멤버십 목록 획득
  const { data: memberships, error: memberError } = await supabase
    .from("trip_members")
    .select("trip_id, role")
    .eq("user_id", userId);

  if (memberError !== null) {
    throw new DeleteActionError("withdraw_failed", memberError.message);
  }

  if (memberships && memberships.length > 0) {
    for (const member of memberships) {
      const tripId = member.trip_id;

      if (member.role === "owner") {
        // 1-1. 여행장인 경우: 여행 통째로 삭제
        // 사진 파일 스토리지 정리
        const { data: photos } = await supabase
          .from("photos")
          .select("thumbnail_url, compressed_url, original_url")
          .eq("trip_id", tripId);

        const storagePaths = [...new Set((photos ?? []).flatMap(photoStoragePaths))];
        if (storagePaths.length > 0) {
          await supabase.storage.from("trip-assets").remove(storagePaths);
        }

        // 여행 삭제
        const { error: tripDelErr } = await supabase.from("trips").delete().eq("id", tripId);
        if (tripDelErr !== null) {
          throw new DeleteActionError("withdraw_trip_del_failed", tripDelErr.message);
        }
      } else {
        // 1-2. 메이트/게스트인 경우: 내 데이터만 정리 후 자동 탈퇴 (leave)
        // 사진 파일 및 데이터 삭제
        const { data: photos } = await supabase
          .from("photos")
          .select("id, thumbnail_url, compressed_url, original_url")
          .eq("trip_id", tripId)
          .eq("uploaded_by", userId);

        if (photos && photos.length > 0) {
          const storagePaths = [...new Set(photos.flatMap(photoStoragePaths))];
          if (storagePaths.length > 0) {
            await supabase.storage.from("trip-assets").remove(storagePaths);
          }
          const photoIds = photos.map(p => p.id);
          await supabase.from("photos").delete().in("id", photoIds);
        }

        // 경비 삭제
        await supabase
          .from("expenses")
          .delete()
          .eq("trip_id", tripId)
          .or(`created_by.eq.${userId},paid_by.eq.${userId}`);

        // 일정 삭제
        await supabase
          .from("schedules")
          .delete()
          .eq("trip_id", tripId)
          .eq("created_by", userId);

        // 장소 삭제
        await supabase
          .from("places")
          .delete()
          .eq("trip_id", tripId)
          .eq("created_by", userId);

        // 멤버십 탈퇴
        await supabase
          .from("trip_members")
          .delete()
          .eq("trip_id", tripId)
          .eq("user_id", userId);
      }
    }
  }

  // 2. 어드민 클라이언트를 통한 계정(auth.users) 최종 삭제
  const adminClient = await createSupabaseAdminClient();
  if (adminClient === null) {
    throw new DeleteActionError("withdraw_failed", "Admin client creation failed");
  }

  const { error: deleteError } = await adminClient.auth.admin.deleteUser(userId);
  if (deleteError !== null) {
    throw new DeleteActionError("withdraw_failed", deleteError.message);
  }

  // 3. 로그아웃 세션 클리어 및 리다이렉트
  await supabase.auth.signOut();

  revalidatePath("/trips");
  revalidatePath("/", "layout");
  redirect("/login");
}
