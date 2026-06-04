import { createSupabaseAdminClient } from "@/lib/supabase/server";

type PushTriggerInput = {
  readonly userIds: readonly string[];
  readonly title: string;
  readonly body: string;
  readonly url: string;
};

// Invokes the 'send-push' Edge Function in the background using service-role credentials
export async function triggerPushNotification(input: PushTriggerInput): Promise<void> {
  const adminClient = createSupabaseAdminClient();
  if (adminClient === null) {
    console.warn("Skipping push dispatch: Supabase admin credentials are missing in this server context.");
    return;
  }

  const uniqueUserIds = Array.from(new Set(input.userIds.filter((id): id is string => typeof id === "string" && id !== "")));
  if (uniqueUserIds.length === 0) {
    return;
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
      console.error("Edge Function 'send-push' invocation returned an error:", error);
    } else {
      console.log("Edge Function 'send-push' finished dispatching notifications:", data);
    }
  } catch (err) {
    console.error("Error executing 'send-push' Edge Function invocation:", err);
  }
}
