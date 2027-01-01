import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import { HTTPError } from "npm:ky@1.10.0";
import webpush from "npm:web-push@3.6.7";
import { z } from "npm:zod@4.1.5";
import type { PushDispatcher, PushMessage } from "./push_contract.ts";
import { fcmCredentials, sendFcm } from "./push_fcm.ts";

const subscriptionSchema = z
	.object({
		id: z.uuid(),
		user_id: z.uuid(),
		endpoint: z.string().min(1),
		p256dh: z.string(),
		auth: z.string().min(1),
	})
	.strict()
	.readonly();
const subscriptionsSchema = z.array(subscriptionSchema);
type PushSubscriptionRow = z.infer<typeof subscriptionSchema>;
const webPushErrorSchema = z.object({ statusCode: z.number().int() });

type DeliveryConfig = {
	readonly supabaseUrl: string;
	readonly serviceRoleKey: string;
	readonly serviceAccountJson: string | undefined;
	readonly vapidPublicKey: string | undefined;
	readonly vapidPrivateKey: string | undefined;
	readonly vapidSubject: string;
};

class PushDeliveryUnavailableError extends Error {
	override readonly name = "PushDeliveryUnavailableError";

	constructor() {
		super("push_subscriptions_unavailable");
	}
}

/** A word for the log: never the message, which can carry a device token. */
function failureCode(error: unknown): string {
	if (error instanceof HTTPError) return String(error.response.status);
	const webPushError = webPushErrorSchema.safeParse(error);
	if (webPushError.success) return String(webPushError.data.statusCode);
	return error instanceof Error ? error.name : "unknown";
}

async function sendWebPush(
	subscription: PushSubscriptionRow,
	message: PushMessage,
): Promise<"sent" | "gone"> {
	try {
		await webpush.sendNotification(
			{
				endpoint: subscription.endpoint,
				keys: { p256dh: subscription.p256dh, auth: subscription.auth },
			},
			JSON.stringify({
				title: message.title,
				body: message.body,
				icon: "/login_logo.png",
				data: { url: message.url },
			}),
		);
		return "sent";
	} catch (error) {
		const parsed = webPushErrorSchema.safeParse(error);
		if (parsed.success && [404, 410].includes(parsed.data.statusCode)) {
			return "gone";
		}
		throw error;
	}
}

export async function connectPushDispatcher(
	config: DeliveryConfig,
): Promise<PushDispatcher> {
	const credentials = await fcmCredentials(config.serviceAccountJson);
	const client = createClient(config.supabaseUrl, config.serviceRoleKey, {
		auth: { autoRefreshToken: false, persistSession: false },
	});
	const { vapidPublicKey, vapidPrivateKey, vapidSubject } = config;
	const webPushReady =
		vapidPublicKey !== undefined && vapidPrivateKey !== undefined;
	if (webPushReady) {
		webpush.setVapidDetails(vapidSubject, vapidPublicKey, vapidPrivateKey);
	}

	async function deliver(
		subscription: PushSubscriptionRow,
		message: PushMessage,
	): Promise<void> {
		const isFcm = subscription.auth === "fcm";
		if (!isFcm && !webPushReady) return;
		const result = isFcm
			? await sendFcm({
					...credentials,
					deviceToken: subscription.endpoint,
					message,
				})
			: await sendWebPush(subscription, message);
		if (result === "gone") {
			await client.from("push_subscriptions").delete().eq("id", subscription.id);
		}
	}

	return {
		async dispatch(messages) {
			const { data, error } = await client
				.from("push_subscriptions")
				.select("id,user_id,endpoint,p256dh,auth")
				.in("user_id", [
					...new Set(messages.map((message) => message.recipient_id)),
				]);
			if (error !== null) throw new PushDeliveryUnavailableError();
			const subscriptions = subscriptionsSchema.parse(data);
			const results = await Promise.allSettled(
				messages.flatMap((message) =>
					subscriptions
						.filter((row) => row.user_id === message.recipient_id)
						.map((row) => deliver(row, message)),
				),
			);
			for (const result of results) {
				if (result.status === "rejected") {
					console.error(`send_push_phone_failed:${failureCode(result.reason)}`);
				}
			}
		},
	};
}
