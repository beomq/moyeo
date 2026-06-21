"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import {
  parseEqualExpenseFormData,
  parseInviteFormData,
  parsePlaceFormData,
  parseScheduleFormData,
  parseTripFormData,
  parseWishlistScheduleConfirmFormData,
  parseWishlistScheduleTargetFormData,
  parseWishlistScheduleVoteFormData
} from "@/lib/formData";
import { placeCategories } from "@/lib/constants";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { normalizeAvatarPath } from "@/lib/supabase/avatar";
import { splitEqualInBase } from "@/lib/settlement";
import { triggerPushNotification } from "@/lib/pushTrigger";
import { buildLocalDateTimeWithOffset } from "@/lib/scheduleDateTime";
import { createWishlistScheduleDescription, nextConfirmedSortOrderForDate, normalizeScheduleStatus } from "@/lib/scheduleWishlist";
import type { ScheduleItem } from "@/lib/types";

class ServerActionError extends Error {
  constructor(readonly code: string, readonly detail: string) {
    super(`${code}:${detail}`);
    this.name = "ServerActionError";
  }
}

async function currentUserIdOrRedirect(nextPath: string): Promise<string> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const { data, error } = await supabase.auth.getUser();
  if (error !== null || data.user === null) {
    redirect(`/login?next=${encodeURIComponent(nextPath)}`);
  }
  return data.user.id;
}

export async function createTripAction(formData: FormData): Promise<void> {
  const input = parseTripFormData(formData);
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  await currentUserIdOrRedirect("/trips/new");
  const { data: tripId, error } = await supabase.rpc("create_trip_with_owner", {
    p_title: input.title,
    p_start_date: input.startDate,
    p_end_date: input.endDate,
    p_description: input.description ?? "",
    p_base_currency: input.baseCurrency,
    p_gphotos_album_url: input.gphotosAlbumUrl ?? ""
  });
  if (error !== null) {
    throw new ServerActionError("create_trip_failed", error.message);
  }
  if (tripId === null) {
    throw new ServerActionError("create_trip_failed", "missing trip id");
  }
  revalidatePath("/trips");
  redirect(`/trips/${tripId}`);
}

export async function createPlaceAction(formData: FormData): Promise<void> {
  const input = parsePlaceFormData(formData);
  const redirectTo = formData.get("redirectTo") as string | null;
  const defaultRedirect = `/trips/${input.tripId}/places`;
  const targetRedirect = redirectTo || defaultRedirect;

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const userId = await currentUserIdOrRedirect(targetRedirect);
  const isWishlist = formData.get("isWishlist") === "true";
  const { data: newPlace, error } = await supabase
    .from("places")
    .insert({
      trip_id: input.tripId,
      name: input.name,
      address: input.address ?? null,
      lat: input.lat,
      lng: input.lng,
      category: input.category,
      memo: input.memo ?? null,
      review: input.review ?? null,
      is_wishlist: isWishlist,
      created_by: userId
    })
    .select("id")
    .single();
  if (error !== null) {
    throw new ServerActionError("create_place_failed", error.message);
  }
  if (newPlace === null) {
    throw new ServerActionError("create_place_failed", "missing place id");
  }

  if (isWishlist) {
    const { data: tripRow, error: tripError } = await supabase
      .from("trips")
      .select("start_date")
      .eq("id", input.tripId)
      .single();

    if (tripError !== null || tripRow === null) {
      throw new ServerActionError("create_place_failed", tripError?.message ?? "missing trip");
    }

    const placeholderStartAt = buildLocalDateTimeWithOffset({ date: tripRow.start_date });
    const { error: scheduleError } = await supabase.from("schedules").insert({
      trip_id: input.tripId,
      place_id: newPlace.id,
      title: input.name,
      description: createWishlistScheduleDescription(input.memo),
      start_at: placeholderStartAt,
      end_at: placeholderStartAt,
      sort_order: 9999,
      status: "wishlist",
      created_by: userId
    });

    if (scheduleError !== null) {
      throw new ServerActionError("create_wishlist_schedule_failed", scheduleError.message);
    }
  }

  revalidatePath(targetRedirect);
  redirect(targetRedirect);
}

export async function updatePlaceAction(formData: FormData): Promise<void> {
  const id = formData.get("id");
  const tripId = formData.get("tripId");
  if (typeof id !== "string" || id.length === 0) {
    throw new ServerActionError("update_place_failed", "missing place id");
  }
  if (typeof tripId !== "string" || tripId.length === 0) {
    throw new ServerActionError("update_place_failed", "missing trip id");
  }
  const name = formData.get("name") as string | null;
  const address = formData.get("address") as string | null;
  const memo = formData.get("memo") as string | null;
  const category = formData.get("category") as string | null;

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const scheduleId = formData.get("scheduleId") as string | null;
  const redirectUrl = scheduleId ? `/trips/${tripId}/schedule/${scheduleId}` : `/trips/${tripId}/schedule`;
  const userId = await currentUserIdOrRedirect(redirectUrl);

  const { data: place, error: placeError } = await supabase
    .from("places")
    .select("created_by")
    .eq("id", id)
    .single();

  if (placeError !== null || !place) {
    throw new ServerActionError("update_place_failed", "장소를 찾을 수 없습니다.");
  }

  const { data: membership, error: membershipError } = await supabase
    .from("trip_members")
    .select("role")
    .eq("trip_id", tripId)
    .eq("user_id", userId)
    .eq("status", "accepted")
    .maybeSingle();

  if (membershipError !== null) {
    throw new ServerActionError("update_place_failed", membershipError.message);
  }

  const isOwner = membership?.role === "owner";
  const isCreator = place.created_by === userId;

  if (!isOwner && !isCreator) {
    throw new ServerActionError("update_place_forbidden", "장소 작성자 또는 방장만 수정할 수 있습니다.");
  }

  const updates: any = {};
  if (name !== null) updates.name = name;
  if (address !== null) updates.address = address;
  if (memo !== null) updates.memo = memo;
  if (category !== null) updates.category = category;

  const { error } = await supabase
    .from("places")
    .update(updates)
    .eq("id", id);

  if (error !== null) {
    throw new ServerActionError("update_place_failed", error.message);
  }

  revalidatePath(`/trips/${tripId}/schedule`);
  if (scheduleId) {
    revalidatePath(`/trips/${tripId}/schedule/${scheduleId}`);
  }
}

export async function quickUpdateScheduleAction(formData: FormData): Promise<void> {
  const id = formData.get("id") as string;
  const tripId = formData.get("tripId") as string;
  const title = formData.get("title") as string;
  const startAt = formData.get("startAt") as string | null;
  const endAt = formData.get("endAt") as string | null;
  const memo = (formData.get("memo") as string) ?? "";

  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");

  const description = JSON.stringify({ memo, links: [] });

  if (startAt) {
    await supabase.from("schedules").update({ title, description, start_at: startAt, end_at: endAt ?? startAt }).eq("id", id);
  } else {
    await supabase.from("schedules").update({ title, description }).eq("id", id);
  }
  revalidatePath(`/trips/${tripId}/schedule`);
}

export async function createScheduleAction(formData: FormData): Promise<void> {
  const input = parseScheduleFormData(formData);
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const userId = await currentUserIdOrRedirect(`/trips/${input.tripId}/schedule`);

  // 1. 만약 장소 검색 정보가 전달되었다면, places 테이블에 먼저 장소 등록
  let finalPlaceId: string | null = null;
  const placeAddress = formData.get("placeAddress") as string | null;
  const placeLatStr = formData.get("placeLat") as string | null;
  const placeLngStr = formData.get("placeLng") as string | null;
  const placeCategory = formData.get("placeCategory") as string | null;
  const placeMemo = formData.get("placeMemo") as string | null;
  const parsedPlaceCategory = placeCategories.find((category) => category === placeCategory) ?? "etc";

  if (placeLatStr && placeLngStr && placeLatStr.trim().length > 0 && placeLngStr.trim().length > 0) {
    const lat = Number(placeLatStr);
    const lng = Number(placeLngStr);
    
    const { data: newPlace, error: placeError } = await supabase
      .from("places")
      .insert({
        trip_id: input.tripId,
        name: input.title, // 사용자가 입력/수정한 장소 이름
        address: placeAddress || null,
        lat,
        lng,
        category: parsedPlaceCategory,
        memo: placeMemo || null,
        created_by: userId
      })
      .select("id")
      .single();

    if (placeError !== null) {
      throw new ServerActionError("create_place_failed", `장소 등록 실패: ${placeError.message}`);
    }
    if (newPlace) {
      finalPlaceId = newPlace.id;
    }
  }

  // 2. 일정 등록
  const { error } = await supabase.from("schedules").insert({
    trip_id: input.tripId,
    place_id: finalPlaceId || (input.placeId ?? null),
    title: input.title,
    description: input.description ?? null,
    start_at: input.startAt,
    end_at: input.endAt ?? null,
    sort_order: input.sortOrder,
    created_by: userId
  });
  if (error !== null) {
    throw new ServerActionError("create_schedule_failed", error.message);
  }
  revalidatePath(`/trips/${input.tripId}/schedule`);
  redirect(`/trips/${input.tripId}/schedule`);
}

export async function updateScheduleAction(formData: FormData): Promise<void> {
  const scheduleId = formData.get("id");
  if (typeof scheduleId !== "string" || scheduleId.length === 0) {
    throw new ServerActionError("update_schedule_failed", "missing schedule id");
  }
  const input = parseScheduleFormData(formData);
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const userId = await currentUserIdOrRedirect(`/trips/${input.tripId}/schedule/${scheduleId}`);

  const { data: schedule, error: scheduleError } = await supabase
    .from("schedules")
    .select("created_by")
    .eq("id", scheduleId)
    .single();

  if (scheduleError !== null || !schedule) {
    throw new ServerActionError("update_schedule_failed", "일정을 찾을 수 없습니다.");
  }

  const { data: membership, error: membershipError } = await supabase
    .from("trip_members")
    .select("role")
    .eq("trip_id", input.tripId)
    .eq("user_id", userId)
    .eq("status", "accepted")
    .maybeSingle();

  if (membershipError !== null) {
    throw new ServerActionError("update_schedule_failed", membershipError.message);
  }

  const isOwner = membership?.role === "owner";
  const isCreator = schedule.created_by === userId;

  if (!isOwner && !isCreator) {
    throw new ServerActionError("update_schedule_forbidden", "일정 작성자 또는 방장만 수정할 수 있습니다.");
  }
  
  const { data: updatedSchedule, error } = await supabase
    .from("schedules")
    .update({
      place_id: input.placeId ?? null,
      title: input.title,
      description: input.description ?? null,
      start_at: input.startAt,
      end_at: input.endAt ?? null,
      sort_order: input.sortOrder
    })
    .eq("id", scheduleId)
    .select("place_id")
    .single();

  if (error !== null) {
    throw new ServerActionError("update_schedule_failed", error.message);
  }

  if (updatedSchedule && updatedSchedule.place_id) {
    await supabase
      .from("places")
      .update({ name: input.title })
      .eq("id", updatedSchedule.place_id);
  }

  revalidatePath(`/trips/${input.tripId}/schedule`);
  revalidatePath(`/trips/${input.tripId}/schedule/${scheduleId}`);
}

export async function createInviteAction(formData: FormData): Promise<void> {
  const input = parseInviteFormData(formData);
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const userId = await currentUserIdOrRedirect(`/trips/${input.tripId}/settings`);
  const expiresAt = new Date(Date.now() + input.expiresInDays * 24 * 60 * 60 * 1000).toISOString();
  const { error } = await supabase.from("trip_invites").insert({
    trip_id: input.tripId,
    email: input.email ?? null,
    role: input.role,
    expires_at: expiresAt,
    max_uses: input.maxUses,
    used_count: 0,
    is_active: true,
    created_by: userId
  });
  if (error !== null) {
    throw new ServerActionError("create_invite_failed", error.message);
  }
  revalidatePath(`/trips/${input.tripId}/settings`);
  redirect(`/trips/${input.tripId}/settings`);
}

export async function createEqualExpenseAction(formData: FormData): Promise<void> {
  const input = parseEqualExpenseFormData(formData);
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const userId = await currentUserIdOrRedirect(`/trips/${input.tripId}/expenses`);
  
  // Custom checks for participantIds fallback (if empty, load all trip members)
  const payerType = (formData.get("payerType") as string) || "individual";
  const usageType = (formData.get("usageType") as string) || "shared";
  const payMethod = (formData.get("payMethod") as string) || "card";

  // Custom checks for participantIds fallback (if empty, load all trip members)
  let participantIds = input.participantIds;
  if (payerType === "individual" && usageType === "individual") {
    // 개인 돈으로 개인 용도로 산 것은 동행자들과 분할하지 않고 본인 1인에게만 매핑
    participantIds = [userId];
  } else if (participantIds.length === 0) {
    const { data: membersData } = await supabase
      .from("trip_members")
      .select("user_id")
      .eq("trip_id", input.tripId);
    if (membersData) {
      participantIds = membersData
        .map((m: any) => m.user_id)
        .filter((id): id is string => typeof id === "string");
    }
    if (participantIds.length === 0) {
      participantIds = [userId];
    }
  }

  // Handle schedule linkage and settlementStatus
  const scheduleId = formData.get("scheduleId");
  const settlementStatus = formData.get("settlementStatus") || "unsplit";

  // Authorization checks
  const { data: member } = await supabase
    .from("trip_members")
    .select("role")
    .eq("trip_id", input.tripId)
    .eq("user_id", userId)
    .maybeSingle();
  const isOwner = member?.role === "owner";

  if (payerType === "shared" && !isOwner) {
    throw new ServerActionError("create_expense_failed", "공금 경비는 총무만 등록할 수 있습니다.");
  }
  if (payerType === "shared" && usageType === "individual") {
    throw new ServerActionError("create_expense_failed", "공금은 개인 용도로 사용할 수 없습니다.");
  }

  const packedMemo = JSON.stringify({
    note: input.memo ?? "",
    payerType,
    usageType,
    payMethod,
    isDeposit: false
  });

  const { data: expense, error: expenseError } = await supabase
    .from("expenses")
    .insert({
      trip_id: input.tripId,
      schedule_id: typeof scheduleId === "string" && scheduleId.length > 0 ? scheduleId : null,
      title: input.title,
      total_amount: input.totalAmount,
      currency: input.currency,
      fx_rate: input.fxRate,
      paid_by: userId, // 결제자는 항상 본인
      split_type: "equal",
      settlement_status: typeof settlementStatus === "string" ? settlementStatus : "unsplit",
      usage_type: usageType,
      expense_date: input.expenseDate,
      memo: packedMemo,
      created_by: userId
    } as any)
    .select("id, amount_base")
    .single();

  if (expenseError !== null) {
    throw new ServerActionError("create_expense_failed", expenseError.message);
  }

  const participants = splitEqualInBase(expense.amount_base, participantIds, userId).map((participant) => ({
    expense_id: expense.id,
    user_id: participant.userId,
    amount: participant.amount,
    is_settled: participant.isSettled
  }));

  const { error: participantError } = await supabase.from("expense_participants").insert(participants);
  if (participantError !== null) {
    throw new ServerActionError("create_expense_participants_failed", participantError.message);
  }

  revalidatePath(`/trips/${input.tripId}/expenses`);
  if (typeof scheduleId === "string" && scheduleId.length > 0) {
    revalidatePath(`/trips/${input.tripId}/schedule/${scheduleId}`);
  }
}

export async function updateExpenseSplitAction(formData: FormData): Promise<void> {
  const tripId = formData.get("tripId") as string;
  const expenseId = formData.get("expenseId") as string;
  const splitType = formData.get("splitType") as "equal" | "item";
  const participantsJson = formData.get("participantsJson") as string;
  const itemsJson = formData.get("itemsJson") as string;
  const memo = formData.get("memo") as string | null;

  const payerType = (formData.get("payerType") as string) || "individual";
  const usageType = (formData.get("usageType") as string) || "shared";

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  
  const participants = JSON.parse(participantsJson) as Array<{ userId: string; amount: number }>;
  
  // 1. Update expense split_type, memo, and usage_type
  const { error: expenseError } = await supabase
    .from("expenses")
    .update({ 
      split_type: splitType,
      usage_type: usageType,
      ...(memo ? { memo } : {})
    })
    .eq("id", expenseId);
  if (expenseError !== null) {
    throw new Error(expenseError.message);
  }

  // 2. Clear old participants and insert new ones
  await supabase.from("expense_participants").delete().eq("expense_id", expenseId);
  const { error: participantError } = await (supabase as any)
    .from("expense_participants")
    .insert(participants.map(p => ({
      expense_id: expenseId,
      user_id: p.userId,
      amount: p.amount,
      is_settled: false
    })));
  if (participantError !== null) {
    throw new Error(participantError.message);
  }

  // 3. Clear old items/members and insert new ones if splitType is 'item'
  await supabase.from("expense_items").delete().eq("expense_id", expenseId);
  if (splitType === "item" && itemsJson) {
    const items = JSON.parse(itemsJson) as Array<{ name: string; amount: number; participantIds: string[] }>;
    for (const item of items) {
      const { data: insertedItem, error: itemError } = await (supabase as any)
        .from("expense_items")
        .insert({ expense_id: expenseId, name: item.name, amount: item.amount })
        .select("id")
        .single();
      if (itemError === null && insertedItem) {
        const itemMembers = item.participantIds.map(userId => ({
          expense_item_id: insertedItem.id,
          user_id: userId
        }));
        await (supabase as any).from("expense_item_members").insert(itemMembers);
      }
    }
  }

  revalidatePath(`/trips/${tripId}/expenses`);
  redirect(`/trips/${tripId}/expenses`);
}

export async function acceptInviteAction(formData: FormData): Promise<void> {
  const token = formData.get("token") as string;
  if (!token) {
    throw new Error("missing invite token");
  }
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }

  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError !== null || userData.user === null) {
    throw new Error("로그인이 필요합니다.");
  }

  const userId = userData.user.id;
  const userEmail = userData.user.email ?? "여행자";
  const userName = userData.user.user_metadata?.['name'] || userEmail.split("@")[0] || "여행자";

  const { data: profile } = await supabase
    .from("profiles")
    .select("id")
    .eq("id", userId)
    .maybeSingle();

  if (profile === null) {
    await supabase
      .from("profiles")
      .insert({
        id: userId,
        email: userEmail,
        name: userName.slice(0, 2),
        avatar_url: userData.user.user_metadata?.['avatar_url'] || null,
        updated_at: new Date().toISOString()
      });
  }
  
  const { data: tripId, error } = await supabase.rpc("accept_trip_invite", { p_token: token });
  if (error !== null) {
    throw new ServerActionError("accept_invite_failed", error.message);
  }

  // Trigger push notification to other trip members in background
  try {
    const { data: membersData } = await supabase
      .from("trip_members")
      .select("user_id")
      .eq("trip_id", tripId);
    
    if (membersData) {
      const otherMemberIds = membersData
        .map((m: any) => m.user_id)
        .filter((id): id is string => typeof id === "string" && id !== userId);
      
      if (otherMemberIds.length > 0) {
        triggerPushNotification({
          userIds: otherMemberIds,
          title: "새로운 멤버 합류 🎉",
          body: `${userName}님이 여행 동행자로 합류하셨습니다!`,
          url: `/trips/${tripId}`,
          type: "member_join",
          dedupeKey: `member_join:${tripId}:${userId}`,
          tripId
        });
      }
    }
  } catch (pushErr) {
    console.error("멤버 합류 알림 발송 중 오류:", pushErr);
  }
  
  revalidatePath(`/trips/${tripId}`);
  revalidatePath("/trips");
  revalidatePath("/", "layout");
  redirect(`/trips/${tripId}`);
}

export async function updateTripAction(formData: FormData): Promise<void> {
  const tripId = formData.get("id");
  if (typeof tripId !== "string" || tripId.length === 0) {
    throw new ServerActionError("update_trip_failed", "missing trip id");
  }
  const title = formData.get("title");
  const startDate = formData.get("startDate");
  const endDate = formData.get("endDate");
  const description = formData.get("description");
  const baseCurrency = formData.get("baseCurrency");
  const gphotosAlbumUrl = formData.get("gphotosAlbumUrl");

  if (typeof title !== "string" || typeof startDate !== "string" || typeof endDate !== "string") {
    throw new ServerActionError("update_trip_failed", "invalid trip data");
  }

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  await currentUserIdOrRedirect(`/trips/${tripId}`);

  const { error } = await supabase
    .from("trips")
    .update({
      title,
      start_date: startDate,
      end_date: endDate,
      description: typeof description === "string" ? description : null,
      base_currency: typeof baseCurrency === "string" ? baseCurrency : "KRW",
      gphotos_album_url: typeof gphotosAlbumUrl === "string" ? gphotosAlbumUrl : null
    })
    .eq("id", tripId);

  if (error !== null) {
    throw new ServerActionError("update_trip_failed", error.message);
  }
  revalidatePath(`/trips`);
  revalidatePath(`/trips/${tripId}`);
}

export async function voteOnWishlistScheduleAction(formData: FormData): Promise<void> {
  const input = parseWishlistScheduleVoteFormData(formData);

  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");

  const userId = await currentUserIdOrRedirect(`/trips/${input.tripId}/places`);

  const { data: wishlistSchedule, error: scheduleError } = await supabase
    .from("schedules")
    .select("id")
    .eq("id", input.scheduleId)
    .eq("trip_id", input.tripId)
    .eq("status", "wishlist")
    .maybeSingle();
  if (scheduleError !== null) {
    throw new ServerActionError("vote_wishlist_schedule_failed", scheduleError.message);
  }
  if (wishlistSchedule === null) {
    throw new ServerActionError("vote_wishlist_schedule_failed", "wishlist schedule not found");
  }

  const { error } = await supabase.from("schedule_votes").upsert(
    { trip_id: input.tripId, schedule_id: input.scheduleId, user_id: userId, vote: input.vote },
    { onConflict: "schedule_id,user_id" }
  );
  if (error !== null) {
    throw new ServerActionError("vote_wishlist_schedule_failed", error.message);
  }
  revalidatePath(`/trips/${input.tripId}/places`);
  revalidatePath(`/trips/${input.tripId}/schedule/${input.scheduleId}`);
}

export async function removeWishlistPlaceAction(formData: FormData): Promise<void> {
  const input = parseWishlistScheduleTargetFormData(formData);

  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");

  await currentUserIdOrRedirect(`/trips/${input.tripId}/places`);

  const { data: schedule, error: scheduleError } = await supabase
    .from("schedules")
    .select("place_id")
    .eq("id", input.scheduleId)
    .eq("trip_id", input.tripId)
    .eq("status", "wishlist")
    .maybeSingle();
  if (scheduleError !== null) {
    throw new ServerActionError("remove_wishlist_schedule_failed", scheduleError.message);
  }

  const { error } = await supabase
    .from("schedules")
    .delete()
    .eq("id", input.scheduleId)
    .eq("trip_id", input.tripId)
    .eq("status", "wishlist");
  if (error !== null) {
    throw new ServerActionError("remove_wishlist_schedule_failed", error.message);
  }

  if (schedule?.place_id) {
    await supabase
      .from("places")
      .delete()
      .eq("id", schedule.place_id)
      .eq("trip_id", input.tripId)
      .eq("is_wishlist", true);
  }

  revalidatePath(`/trips/${input.tripId}/places`);
  revalidatePath(`/trips/${input.tripId}/schedule/${input.scheduleId}`);
}

export async function addWishlistToScheduleAction(formData: FormData): Promise<void> {
  const input = parseWishlistScheduleConfirmFormData(formData);

  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");

  await currentUserIdOrRedirect(`/trips/${input.tripId}/places`);

  const startAt = buildLocalDateTimeWithOffset({
    date: input.date,
    ...(input.time === undefined ? {} : { time: input.time })
  });
  const { data: scheduleRows, error: scheduleRowsError } = await supabase
    .from("schedules")
    .select("*")
    .eq("trip_id", input.tripId);

  if (scheduleRowsError !== null || scheduleRows === null) {
    throw new ServerActionError("confirm_wishlist_schedule_failed", scheduleRowsError?.message ?? "missing schedules");
  }

  const schedulesForSort = scheduleRows.map((row): ScheduleItem => ({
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
  }));
  const sortOrder = nextConfirmedSortOrderForDate(schedulesForSort, input.date);

  const { data: updatedSchedule, error } = await supabase
    .from("schedules")
    .update({ status: "confirmed", start_at: startAt, end_at: startAt, sort_order: sortOrder })
    .eq("id", input.scheduleId)
    .eq("trip_id", input.tripId)
    .eq("status", "wishlist")
    .select("place_id")
    .single();

  if (error !== null) {
    throw new ServerActionError("confirm_wishlist_schedule_failed", error.message);
  }

  if (updatedSchedule.place_id) {
    await supabase
      .from("places")
      .update({ is_wishlist: false })
      .eq("id", updatedSchedule.place_id)
      .eq("trip_id", input.tripId);
  }

  revalidatePath(`/trips/${input.tripId}/places`);
  revalidatePath(`/trips/${input.tripId}/schedule`);
  revalidatePath(`/trips/${input.tripId}/schedule/${input.scheduleId}`);
}

export async function updateProfileAction(formData: FormData): Promise<void> {
  const nameValue = formData.get("name");
  const name = typeof nameValue === "string" ? nameValue.trim().slice(0, 2) : "";
  const avatarFile = formData.get("avatarFile");
  const deleteAvatar = formData.get("deleteAvatar") === "true";

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError !== null || userData.user === null) {
    redirect(`/login?next=${encodeURIComponent("/mypage")}`);
  }
  const userId = userData.user.id;
  const userEmail = userData.user.email ?? "여행자";

  // 새 이미지를 업로드한 경우에만 avatar_url 을 갱신한다. 비공개 버킷이므로
  // public URL 이 아닌 storage object path 를 저장하고, 표시 시점에 signed URL 로 변환한다.
  let newAvatarPath: string | null = null;

  if (!deleteAvatar && avatarFile instanceof File && avatarFile.size > 0) {
    const fileExt = avatarFile.name.split(".").pop();
    const fileName = `${Date.now()}.${fileExt}`;
    const filePath = `avatars/${userId}/${fileName}`;

    const { error: uploadError } = await supabase.storage
      .from("trip-assets")
      .upload(filePath, avatarFile, {
        contentType: avatarFile.type,
        upsert: true
      });

    if (uploadError !== null) {
      throw new ServerActionError("update_profile_failed", `프로필 이미지 업로드 실패: ${uploadError.message}`);
    }

    newAvatarPath = filePath;
  }

  const { data: existingProfile, error: selectError } = await supabase
    .from("profiles")
    .select("id")
    .eq("id", userId)
    .maybeSingle();

  if (selectError !== null) {
    throw new ServerActionError("update_profile_failed", `기존 프로필 조회 실패: ${selectError.message}`);
  }

  let dbError;
  if (existingProfile === null) {
    const { error: insertError } = await supabase
      .from("profiles")
      .insert({
        id: userId,
        email: userEmail,
        name: name.length > 0 ? name : null,
        avatar_url: deleteAvatar ? null : newAvatarPath,
        updated_at: new Date().toISOString()
      });
    dbError = insertError;
  } else {
    const updatePayload: { name: string | null; updated_at: string; avatar_url?: string | null } = {
      name: name.length > 0 ? name : null,
      updated_at: new Date().toISOString()
    };
    if (deleteAvatar) {
      updatePayload.avatar_url = null;
    } else if (newAvatarPath !== null) {
      updatePayload.avatar_url = newAvatarPath;
    }
    const { error: updateError } = await supabase
      .from("profiles")
      .update(updatePayload)
      .eq("id", userId);
    dbError = updateError;
  }

  if (dbError !== null && dbError !== undefined) {
    throw new ServerActionError("update_profile_failed", dbError.message);
  }
  revalidatePath("/mypage");
  revalidatePath("/trips");
  revalidatePath("/", "layout");
}

export async function removeProfileAvatarAction(): Promise<void> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError !== null || userData.user === null) {
    redirect(`/login?next=${encodeURIComponent("/mypage")}`);
  }
  const userId = userData.user.id;

  const { data: profile } = await supabase
    .from("profiles")
    .select("avatar_url")
    .eq("id", userId)
    .maybeSingle();

  const storedPath = normalizeAvatarPath(profile?.avatar_url ?? null);
  if (storedPath !== null) {
    // 스토리지 파일 삭제 실패는 치명적이지 않으므로 무시하고 DB 비우기를 진행한다.
    await supabase.storage.from("trip-assets").remove([storedPath]);
  }

  const { error: updateError } = await supabase
    .from("profiles")
    .update({ avatar_url: null, updated_at: new Date().toISOString() })
    .eq("id", userId);
  if (updateError !== null) {
    throw new ServerActionError("remove_avatar_failed", updateError.message);
  }
  revalidatePath("/mypage");
  revalidatePath("/trips");
  revalidatePath("/", "layout");
}

export async function createDepositRequestAction(formData: FormData): Promise<void> {
  const tripId = formData.get("tripId") as string;
  const amountStr = formData.get("amount") as string;
  const note = formData.get("note") as string;
  const targetUserId = formData.get("targetUserId") as string;
  const expenseDate = formData.get("expenseDate") as string;

  const amount = Number(amountStr);
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  
  const userId = await currentUserIdOrRedirect(`/trips/${tripId}/expenses`);

  const packedMemo = JSON.stringify({
    note: note || "공금 회비 요청",
    payerType: "shared",
    payMethod: "cash",
    isDeposit: true,
    isRequest: true,
    requestStatus: "pending"
  });

  const { error } = await supabase.from("expenses").insert({
    trip_id: tripId,
    title: `${note || "공금 회비 요청"}`,
    total_amount: amount,
    currency: "KRW",
    fx_rate: 1,
    paid_by: targetUserId,
    split_type: "equal",
    expense_date: expenseDate,
    memo: packedMemo,
    created_by: userId
  } as any);

  if (error !== null) {
    throw new ServerActionError("create_deposit_request_failed", error.message);
  }

  // Trigger push notification to targeted member
  try {
    const { data: senderProfile } = await supabase
      .from("profiles")
      .select("name")
      .eq("id", userId)
      .maybeSingle();
    
    const senderName = senderProfile?.name || "총무";

    triggerPushNotification({
      userIds: [targetUserId],
      title: "공금 회비 납부 요청 💰",
      body: `${senderName}님이 회비 ${amount.toLocaleString()}원 납부를 요청했습니다: "${note || '공금 회비 요청'}"`,
      url: `/trips/${tripId}/expenses`,
      type: "deposit_request",
      dedupeKey: `deposit_request:${tripId}:${targetUserId}`,
      tripId
    });
  } catch (pushErr) {
    console.error("회비 납부 요청 알림 발송 중 오류:", pushErr);
  }

  revalidatePath(`/trips/${tripId}/expenses`);
  redirect(`/trips/${tripId}/expenses`);
}

export async function updateDepositRequestStatusAction(formData: FormData): Promise<void> {
  const tripId = formData.get("tripId") as string;
  const expenseId = formData.get("expenseId") as string;
  const newStatus = formData.get("status") as "pending" | "sent" | "completed";

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }

  await currentUserIdOrRedirect(`/trips/${tripId}/expenses`);

  const { data: expense, error: fetchError } = await supabase
    .from("expenses")
    .select("memo")
    .eq("id", expenseId)
    .single();

  if (fetchError !== null || !expense) {
    throw new Error("Expense not found");
  }

  let memoObj = { note: "", payerType: "shared", payMethod: "cash", isDeposit: true, isRequest: true, requestStatus: "pending" };
  try {
    if (expense.memo) {
      memoObj = { ...memoObj, ...JSON.parse(expense.memo) };
    }
  } catch {}

  memoObj.requestStatus = newStatus;

  const { error: updateError } = await supabase
    .from("expenses")
    .update({
      memo: JSON.stringify(memoObj)
    } as any)
    .eq("id", expenseId);

  if (updateError !== null) {
    throw new Error(updateError.message);
  }

  revalidatePath(`/trips/${tripId}/expenses`);
  redirect(`/trips/${tripId}/expenses`);
}

export async function savePushSubscriptionAction(input: {
  endpoint: string;
  p256dh: string;
  auth: string;
}): Promise<void> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const userId = await currentUserIdOrRedirect("/mypage");

  const { error } = await supabase
    .from("push_subscriptions")
    .upsert({
      user_id: userId,
      endpoint: input.endpoint,
      p256dh: input.p256dh,
      auth: input.auth
    }, {
      onConflict: "endpoint"
    });

  if (error !== null) {
    console.error("Save push subscription error:", error);
    throw new Error(`구독 저장 실패: ${error.message}`);
  }
}

export async function deletePushSubscriptionAction(endpoint: string): Promise<void> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    throw new Error("Supabase 환경 변수가 정의되지 않았습니다.");
  }
  const userId = await currentUserIdOrRedirect("/mypage");

  const { error } = await supabase
    .from("push_subscriptions")
    .delete()
    .eq("user_id", userId)
    .eq("endpoint", endpoint);

  if (error !== null) {
    console.error("Delete push subscription error:", error);
    throw new Error(`구독 해제 실패: ${error.message}`);
  }
}

export async function addShoppingItemAction(formData: FormData): Promise<void> {
  const tripId = formData.get("tripId") as string;
  const name = (formData.get("name") as string)?.trim();
  const category = (formData.get("category") as string) || "etc";
  const targetPriceRaw = formData.get("targetPrice") as string | null;
  const currency = (formData.get("currency") as string) || "JPY";
  const memo = (formData.get("memo") as string) || "";

  if (!tripId || !name) throw new Error("필수 항목 누락");

  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");
  const { data: authData } = await supabase.auth.getUser();
  const userId = authData?.user?.id;
  if (!userId) throw new Error("로그인 필요");

  const targetPrice = targetPriceRaw && targetPriceRaw.trim() ? Number(targetPriceRaw.replace(/[^0-9.]/g, "")) : null;

  await supabase.from("shopping_items").insert({
    trip_id: tripId,
    name,
    category,
    target_price: targetPrice,
    currency,
    memo,
    is_purchased: false,
    created_by: userId
  });
  revalidatePath(`/trips/${tripId}/places`);
}

export async function updateShoppingItemAction(formData: FormData): Promise<void> {
  const id = formData.get("id") as string;
  const tripId = formData.get("tripId") as string;
  const name = (formData.get("name") as string)?.trim();
  const category = (formData.get("category") as string) || "etc";
  const targetPriceRaw = formData.get("targetPrice") as string | null;
  const memo = (formData.get("memo") as string) || "";

  if (!id || !tripId || !name) throw new Error("필수 항목 누락");
  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");

  const targetPrice = targetPriceRaw && targetPriceRaw.trim() ? Number(targetPriceRaw.replace(/[^0-9.]/g, "")) : null;

  await supabase.from("shopping_items").update({
    name, category, target_price: targetPrice, memo, updated_at: new Date().toISOString()
  }).eq("id", id);
  revalidatePath(`/trips/${tripId}/places`);
}

export async function toggleShoppingPurchasedAction(formData: FormData): Promise<void> {
  const id = formData.get("id") as string;
  const tripId = formData.get("tripId") as string;
  const isPurchased = formData.get("isPurchased") === "true";
  const actualPriceRaw = formData.get("actualPrice") as string | null;

  if (!id || !tripId) throw new Error("필수 항목 누락");
  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");

  const actualPrice = actualPriceRaw && actualPriceRaw.trim() ? Number(actualPriceRaw.replace(/[^0-9.]/g, "")) : null;

  await supabase.from("shopping_items").update({
    is_purchased: isPurchased,
    actual_price: isPurchased ? actualPrice : null,
    updated_at: new Date().toISOString()
  }).eq("id", id);
  revalidatePath(`/trips/${tripId}/places`);
}

export async function deleteShoppingItemAction(formData: FormData): Promise<void> {
  const id = formData.get("id") as string;
  const tripId = formData.get("tripId") as string;
  if (!id || !tripId) throw new Error("필수 항목 누락");
  const supabase = await createSupabaseServerClient();
  if (supabase === null) throw new Error("Supabase 없음");
  await supabase.from("shopping_items").delete().eq("id", id);
  revalidatePath(`/trips/${tripId}/places`);
}

export async function sendSettlementReminderAction(formData: FormData): Promise<{ ok: boolean; detail?: string; reason?: string }> {
  const tripId = formData.get("tripId") as string;
  const toUserId = formData.get("toUserId") as string;
  const fromUserId = formData.get("fromUserId") as string;
  const amountStr = formData.get("amount") as string;
  const amount = Number(amountStr);

  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return { ok: false, reason: "supabase_missing" };
  }
  const userId = await currentUserIdOrRedirect(`/trips/${tripId}/expenses`);

  if (userId !== toUserId) {
    return { ok: false, reason: "unauthorized" };
  }

  const { data: senderProfile } = await supabase
    .from("profiles")
    .select("name")
    .eq("id", toUserId)
    .maybeSingle();

  const senderName = senderProfile?.name || "결제자";

  const result = await triggerPushNotification({
    userIds: [fromUserId],
    title: "여행 경비 정산 요청 💸",
    body: `${senderName}님이 정산 금액 ${Math.round(amount).toLocaleString()}원 송금을 요청했습니다.`,
    url: `/trips/${tripId}/expenses`,
    type: "settlement",
    dedupeKey: `settlement:${tripId}:${toUserId}`,
    tripId
  });

  if (!result.ok) {
    return { ok: false, reason: result.reason };
  }

  return { ok: true, detail: `${result.sent}/${result.total} subscriptions notified` };
}

