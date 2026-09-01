import { z } from "zod";

const pushAcceptedSchema = z
  .object({ accepted: z.literal(true) })
  .strict();

const PUSH_EVENT_TYPES = [
  "member_join",
  "deposit_request",
  "settlement",
] as const;

export type PushEventType = (typeof PUSH_EVENT_TYPES)[number];

export type PushTriggerInput = {
  readonly tripId: string;
  readonly eventType: PushEventType;
  readonly entityId: string;
  readonly dedupeKey: string;
};

type PushFunctionResult = {
  readonly data: unknown;
  readonly error: { readonly message?: string } | null;
};

export type PushFunctionClient = {
  readonly functions: {
    invoke(
      name: string,
      options: { readonly body: PushTriggerInput },
    ): Promise<PushFunctionResult>;
  };
};

export type PushTriggerResult =
  | { readonly ok: true }
  | { readonly ok: false; readonly reason: "push_event_rejected" };

export async function triggerPushNotification(
  client: PushFunctionClient,
  input: PushTriggerInput,
): Promise<PushTriggerResult> {
  const { data, error } = await client.functions.invoke("send-push", {
    body: input,
  });
  if (error !== null || !pushAcceptedSchema.safeParse(data).success) {
    return { ok: false, reason: "push_event_rejected" };
  }
  return { ok: true };
}
