import { createSupabaseAdminClient } from "@/lib/supabase/server";

type PushTriggerInput = {
  readonly userIds: readonly string[];
  readonly title: string;
  readonly body: string;
  readonly url: string;
  readonly type?: string;
  readonly dedupeKey?: string;
  readonly tripId?: string;
};

type PushTriggerResult =
  | { ok: true; sent: number; total: number }
  | { ok: false; reason: string };

// Invokes the 'send-push' Edge Function in the background using service-role credentials
export async function triggerPushNotification(input: PushTriggerInput): Promise<PushTriggerResult> {
  const adminClient = createSupabaseAdminClient();
  if (adminClient === null) {
    console.warn("Skipping push dispatch: SUPABASE_SERVICE_ROLE_KEY is missing.");
    return { ok: false, reason: "admin_client_missing" };
  }

  const uniqueUserIds = Array.from(new Set(input.userIds.filter((id): id is string => typeof id === "string" && id !== "")));
  if (uniqueUserIds.length === 0) {
    return { ok: false, reason: "no_target_users" };
  }

  // 인앱 알림 내역 저장 (dedupeKey 있을 때만 — 같은 키는 최근으로 대체)
  if (input.dedupeKey) {
    try {
      const nowIso = new Date().toISOString();
      const rows = uniqueUserIds.map((uid) => ({
        trip_id: input.tripId ?? null,
        user_id: uid,
        type: input.type ?? "general",
        title: input.title,
        body: input.body,
        url: input.url,
        dedupe_key: input.dedupeKey!,
        is_read: false,
        created_at: nowIso
      }));
      await adminClient.from("notifications").upsert(rows, { onConflict: "user_id,dedupe_key" });
    } catch (notifErr) {
      console.error("알림 내역 저장 실패:", notifErr);
    }
  }

  try {
    const { data, error } = await adminClient.functions.invoke("send-push", {
      body: {
        userIds: uniqueUserIds,
        title: input.title,
        body: input.body,
        url: input.url
      }
    });

    if (error !== null) {
      // FunctionsHttpError 인 경우 실제 응답 본문에서 에러 메시지 추출 시도
      let errorDetail = String(error);
      try {
        if (typeof (error as any).context?.json === "function") {
          const body = await (error as any).context.json();
          errorDetail = body?.error ?? body?.message ?? JSON.stringify(body);
        } else if ((error as any).message) {
          errorDetail = (error as any).message;
        }
      } catch {
        // 파싱 실패 시 원래 에러 문자열 사용
      }
      console.error("Edge Function 'send-push' error:", errorDetail);
      return { ok: false, reason: `edge_function_error: ${errorDetail}` };
    }

    // data가 { sent, total } 구조로 반환됨
    const sent = (data as any)?.sent ?? 0;
    const total = (data as any)?.total ?? uniqueUserIds.length;
    console.log(`Push dispatched: ${sent}/${total} subscriptions notified.`, data);
    return { ok: true, sent, total };
  } catch (err: any) {
    console.error("Error invoking 'send-push' Edge Function:", err);
    return { ok: false, reason: `exception: ${err?.message ?? String(err)}` };
  }
}
