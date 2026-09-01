import { describe, expect, test } from "bun:test";
import {
  triggerPushNotification,
  type PushFunctionClient,
} from "../lib/pushTrigger";

describe("triggerPushNotification", () => {
  test("sends only the canonical authenticated event payload", async () => {
    // Given
    let invocation:
      | {
          readonly name: string;
          readonly body: Readonly<Record<string, unknown>>;
        }
      | undefined;
    const client: PushFunctionClient = {
      functions: {
        async invoke(name, options) {
          invocation = { name, body: options.body };
          return { data: { accepted: true }, error: null };
        },
      },
    };

    // When
    const result = await triggerPushNotification(client, {
      tripId: "48000000-0000-4000-8000-000000000101",
      eventType: "member_join",
      entityId: "48000000-0000-4000-8000-000000000002",
      dedupeKey: "member_join:fixture",
    });

    // Then
    expect(result).toEqual({ ok: true });
    expect(invocation).toEqual({
      name: "send-push",
      body: {
        tripId: "48000000-0000-4000-8000-000000000101",
        eventType: "member_join",
        entityId: "48000000-0000-4000-8000-000000000002",
        dedupeKey: "member_join:fixture",
      },
    });
    expect(invocation?.body).not.toHaveProperty("userIds");
    expect(invocation?.body).not.toHaveProperty("title");
    expect(invocation?.body).not.toHaveProperty("url");
  });

  test("returns a stable failure without provider details", async () => {
    // Given
    const client: PushFunctionClient = {
      functions: {
        async invoke() {
          return {
            data: null,
            error: { message: "provider-secret-shaped-detail" },
          };
        },
      },
    };

    // When
    const result = await triggerPushNotification(client, {
      tripId: "48000000-0000-4000-8000-000000000101",
      eventType: "settlement",
      entityId: "48000000-0000-4000-8000-000000000003",
      dedupeKey: "settlement:fixture",
    });

    // Then
    expect(result).toEqual({ ok: false, reason: "push_event_rejected" });
    expect(JSON.stringify(result)).not.toContain("provider-secret-shaped-detail");
  });
});
