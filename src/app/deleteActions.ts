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

export async function withdrawUserAction(): Promise<{ success: boolean; error?: string }> {
  try {
    const supabase = await createSupabaseServerClient();
    if (supabase === null) {
      return { success: false, error: "Supabase server client creation failed" };
    }

    const { data: authData, error: authError } = await supabase.auth.getUser();
    if (authError !== null || authData.user === null) {
      return { success: false, error: authError?.message ?? "User session not found" };
    }
    const userId = authData.user.id;

    // 1. 사용자가 방장(owner)인 여행 목록 획득하여 통째로 삭제
    const { data: ownerMemberships, error: ownerError } = await supabase
      .from("trip_members")
      .select("trip_id")
      .eq("user_id", userId)
      .eq("role", "owner");

    if (ownerError !== null) {
      return { success: false, error: `Failed to query owner memberships: ${ownerError.message}` };
    }

    if (ownerMemberships && ownerMemberships.length > 0) {
      for (const member of ownerMemberships) {
        const tripId = member.trip_id;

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
          return { success: false, error: `Failed to delete owned trip: ${tripDelErr.message}` };
        }
      }
    }

    // 2. 사용자가 올렸던 모든 사진(전체 여행 대상) 조회 및 스토리지 파일 정리 후 사진 테이블 삭제
    const { data: myPhotos, error: photoQueryError } = await supabase
      .from("photos")
      .select("id, thumbnail_url, compressed_url, original_url")
      .eq("uploaded_by", userId);

    if (photoQueryError === null && myPhotos && myPhotos.length > 0) {
      const storagePaths = [...new Set(myPhotos.flatMap(photoStoragePaths))];
      if (storagePaths.length > 0) {
        await supabase.storage.from("trip-assets").remove(storagePaths);
      }
      const photoIds = myPhotos.map(p => p.id);
      const { error: photoDelErr } = await supabase.from("photos").delete().in("id", photoIds);
      if (photoDelErr !== null) {
        return { success: false, error: `Failed to delete photos: ${photoDelErr.message}` };
      }
    }

    // 3. 외래키 제약조건 우회를 위한 해당 유저의 참조 레코드 전체 일괄 삭제
    
    // 3-1. 경비 개별 아이템 멤버십 정보 삭제
    const { error: eimErr } = await supabase.from("expense_item_members").delete().eq("user_id", userId);
    if (eimErr !== null) return { success: false, error: `expense_item_members delete error: ${eimErr.message}` };

    // 3-2. 경비 참여자 목록에서 본인 삭제
    const { error: epErr } = await supabase.from("expense_participants").delete().eq("user_id", userId);
    if (epErr !== null) return { success: false, error: `expense_participants delete error: ${epErr.message}` };

    // 3-3. 본인이 작성한 영수증 삭제
    const { error: recErr } = await supabase.from("receipts").delete().eq("created_by", userId);
    if (recErr !== null) return { success: false, error: `receipts delete error: ${recErr.message}` };

    // 3-4. 본인이 남긴 장소 링크 정보 삭제
    const { error: plErr } = await supabase.from("place_links").delete().eq("created_by", userId);
    if (plErr !== null) return { success: false, error: `place_links delete error: ${plErr.message}` };

    // 3-5. 본인이 생성했거나 본인이 결제한 경비 삭제
    const { error: expErr } = await supabase.from("expenses").delete().or(`created_by.eq.${userId},paid_by.eq.${userId}`);
    if (expErr !== null) return { success: false, error: `expenses delete error: ${expErr.message}` };

    // 3-6. 본인이 생성한 일정 삭제
    const { error: schErr } = await supabase.from("schedules").delete().eq("created_by", userId);
    if (schErr !== null) return { success: false, error: `schedules delete error: ${schErr.message}` };

    // 3-7. 본인이 생성한 장소 삭제
    const { error: plcErr } = await supabase.from("places").delete().eq("created_by", userId);
    if (plcErr !== null) return { success: false, error: `places delete error: ${plcErr.message}` };

    // 3-8. 본인의 여행 멤버십 정보 전체 삭제
    const { error: memErr } = await supabase.from("trip_members").delete().eq("user_id", userId);
    if (memErr !== null) return { success: false, error: `trip_members delete error: ${memErr.message}` };

    // 4. 어드민 클라이언트를 통한 계정(auth.users) 최종 삭제
    const adminClient = await createSupabaseAdminClient();
    if (adminClient === null) {
      return { success: false, error: "Admin client creation failed. SUPABASE_SERVICE_ROLE_KEY may be missing in Server Environment." };
    }

    const { error: deleteError } = await adminClient.auth.admin.deleteUser(userId);
    if (deleteError !== null) {
      return { success: false, error: `Auth delete user failed: ${deleteError.message}` };
    }

    // 5. 로그아웃 세션 클리어 및 캐시 갱신
    await supabase.auth.signOut();
    revalidatePath("/trips");
    revalidatePath("/", "layout");

    return { success: true };
  } catch (err: any) {
    console.error("Critical error during user withdrawal:", err);
    return { success: false, error: err.message ?? "Unexpected critical error occurred" };
  }
}
