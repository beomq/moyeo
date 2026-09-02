import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import ky from "npm:ky@1.10.0";
import webpush from "npm:web-push@3.6.7";
import { z } from "npm:zod@4.1.5";
import type { PushDispatcher, PushMessage } from "./push_contract.ts";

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
const serviceAccountSchema = z
	.object({
		client_email: z.email(),
		private_key: z.string().min(1),
		project_id: z.string().min(1),
	})
	.readonly();
const oauthResponseSchema = z.object({ access_token: z.string().min(1) });
const webPushErrorSchema = z.object({ statusCode: z.number().int() });

type DeliveryConfig = {
	readonly supabaseUrl: string;
	readonly serviceRoleKey: string;
	readonly serviceAccountJson: string | undefined;
	readonly vapidPublicKey: string | undefined;
	readonly vapidPrivateKey: string | undefined;
	readonly vapidSubject: string;
};

type FcmCredentials = {
	readonly accessToken: string;
	readonly projectId: string;
};

type FcmSendInput = FcmCredentials & {
	readonly deviceToken: string;
	readonly message: PushMessage;
};

export class PushDeliveryConfigurationError extends Error {
	override readonly name = "PushDeliveryConfigurationError";

	constructor() {
		super("push_delivery_configuration_unavailable");
	}
}

function encodeBase64Url(value: string | Uint8Array): string {
	const bytes =
		typeof value === "string" ? new TextEncoder().encode(value) : value;
	let binary = "";
	for (const byte of bytes) binary += String.fromCharCode(byte);
	return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/u, "");
}

async function fcmCredentials(
	serviceAccountJson: string,
): Promise<FcmCredentials> {
	const account = serviceAccountSchema.parse(JSON.parse(serviceAccountJson));
	const now = Math.floor(Date.now() / 1000);
	const header = encodeBase64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
	const claim = encodeBase64Url(
		JSON.stringify({
			iss: account.client_email,
			scope: "https://www.googleapis.com/auth/firebase.messaging",
			aud: "https://oauth2.googleapis.com/token",
			exp: now + 3600,
			iat: now,
		}),
	);
	const pem = account.private_key
		.replace("-----BEGIN PRIVATE KEY-----", "")
		.replace("-----END PRIVATE KEY-----", "")
		.replaceAll(/\s+/gu, "");
	const der = Uint8Array.from(atob(pem), (character) => character.charCodeAt(0));
	const key = await crypto.subtle.importKey(
		"pkcs8",
		der,
		{ name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
		false,
		["sign"],
	);
	const unsignedToken = `${header}.${claim}`;
	const signature = await crypto.subtle.sign(
		"RSASSA-PKCS1-v1_5",
		key,
		new TextEncoder().encode(unsignedToken),
	);
	const response = await ky.post("https://oauth2.googleapis.com/token", {
		timeout: 10_000,
		retry: { limit: 2 },
		body: new URLSearchParams({
			grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
			assertion: `${unsignedToken}.${encodeBase64Url(new Uint8Array(signature))}`,
		}),
	});
	const token = oauthResponseSchema.parse(await response.json());
	return { accessToken: token.access_token, projectId: account.project_id };
}

async function sendFcm(input: FcmSendInput): Promise<boolean> {
	const response = await ky.post(
		`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(input.projectId)}/messages:send`,
		{
			timeout: 10_000,
			retry: { limit: 2, methods: ["post"], statusCodes: [429, 500, 502, 503, 504] },
			throwHttpErrors: false,
			headers: { authorization: `Bearer ${input.accessToken}` },
			json: {
				message: {
					token: input.deviceToken,
					notification: { title: input.message.title, body: input.message.body },
					data: { url: input.message.url },
					android: { notification: { click_action: "FLUTTER_NOTIFICATION_CLICK" } },
					apns: { payload: { aps: { category: "FLUTTER_NOTIFICATION_CLICK" } } },
				},
			},
		},
	);
	if (response.ok) return true;
	return ![400, 404, 410].includes(response.status);
}

export function createPushDispatcher(config: DeliveryConfig): PushDispatcher {
	if (config.supabaseUrl.length === 0 || config.serviceRoleKey.length === 0) {
		throw new PushDeliveryConfigurationError();
	}
	return {
		async dispatch(messages) {
			const client = createClient(config.supabaseUrl, config.serviceRoleKey, {
				auth: { autoRefreshToken: false, persistSession: false },
			});
			const messageByRecipient = new Map(
				messages.map((message) => [message.recipient_id, message]),
			);
			const { data, error } = await client
				.from("push_subscriptions")
				.select("id,user_id,endpoint,p256dh,auth")
				.in("user_id", [...messageByRecipient.keys()]);
			if (error !== null) throw new PushDeliveryConfigurationError();
			const subscriptions = subscriptionsSchema.parse(data);
			if (config.vapidPublicKey !== undefined && config.vapidPrivateKey !== undefined) {
				webpush.setVapidDetails(
					config.vapidSubject,
					config.vapidPublicKey,
					config.vapidPrivateKey,
				);
			}
			let credentials: FcmCredentials | null = null;
			if (config.serviceAccountJson !== undefined) {
				try {
					credentials = await fcmCredentials(config.serviceAccountJson);
				} catch (error) {
					if (!(error instanceof Error)) throw error;
				}
			}
			await Promise.all(
				subscriptions.map(async (subscription) => {
					const message = messageByRecipient.get(subscription.user_id);
					if (message === undefined) return;
					if (subscription.auth === "fcm") {
						if (credentials === null) return;
						const active = await sendFcm({
							...credentials,
							deviceToken: subscription.endpoint,
							message,
						});
						if (!active) {
							await client.from("push_subscriptions").delete().eq("id", subscription.id);
						}
						return;
					}
					if (config.vapidPublicKey === undefined || config.vapidPrivateKey === undefined) return;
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
					} catch (error) {
						const parsed = webPushErrorSchema.safeParse(error);
						if (parsed.success && [404, 410].includes(parsed.data.statusCode)) {
							await client.from("push_subscriptions").delete().eq("id", subscription.id);
						} else if (!(error instanceof Error)) {
							throw error;
						}
					}
				}),
			);
		},
	};
}
