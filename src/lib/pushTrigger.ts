import { createSupabaseAdminClient } from "@/lib/supabase/server";

type PushTriggerInput = {
  readonly userIds: readonly string[];
  readonly title: string;
  readonly body: string;
  readonly url: string;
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
      console.error("Edge Function 'send-push' error:", error);
      return { ok: false, reason: `edge_function_error: ${String(error)}` };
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
