import ky, { HTTPError } from "npm:ky@1.10.0";
import { z } from "npm:zod@4.1.5";
import { type PushMessage, PushNotConfiguredError } from "./push_contract.ts";

const serviceAccountSchema = z
	.object({
		client_email: z.email(),
		private_key: z.string().min(1),
		project_id: z.string().min(1),
	})
	.readonly();
const oauthResponseSchema = z.object({ access_token: z.string().min(1) });
const fcmErrorSchema = z.object({
	error: z.object({
		details: z
			.array(
				z.object({
					errorCode: z.string().optional(),
					fieldViolations: z
						.array(z.object({ field: z.string().optional() }))
						.optional(),
				}),
			)
			.optional(),
	}),
});

export type FcmCredentials = {
	readonly accessToken: string;
	readonly projectId: string;
};

type FcmSendInput = FcmCredentials & {
	readonly deviceToken: string;
	readonly message: PushMessage;
};

function encodeBase64Url(value: string | Uint8Array): string {
	const bytes =
		typeof value === "string" ? new TextEncoder().encode(value) : value;
	let binary = "";
	for (const byte of bytes) binary += String.fromCharCode(byte);
	return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/u, "");
}

async function readServiceAccount(json: string | undefined) {
	if (json === undefined || json.length === 0) {
		throw new PushNotConfiguredError("missing_key");
	}
	try {
		const account = serviceAccountSchema.parse(JSON.parse(json));
		const pem = account.private_key
			.replace("-----BEGIN PRIVATE KEY-----", "")
			.replace("-----END PRIVATE KEY-----", "")
			.replaceAll(/\s+/gu, "");
		const key = await crypto.subtle.importKey(
			"pkcs8",
			Uint8Array.from(atob(pem), (character) => character.charCodeAt(0)),
			{ name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
			false,
			["sign"],
		);
		return { account, key };
	} catch (error) {
		if (
			error instanceof SyntaxError ||
			error instanceof z.ZodError ||
			error instanceof DOMException
		) {
			throw new PushNotConfiguredError("unreadable_key");
		}
		throw error;
	}
}

export async function fcmCredentials(
	serviceAccountJson: string | undefined,
): Promise<FcmCredentials> {
	const { account, key } = await readServiceAccount(serviceAccountJson);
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
	const unsignedToken = `${header}.${claim}`;
	const signature = await crypto.subtle.sign(
		"RSASSA-PKCS1-v1_5",
		key,
		new TextEncoder().encode(unsignedToken),
	);
	const response = await ky.post("https://oauth2.googleapis.com/token", {
		timeout: 10_000,
		retry: { limit: 2, methods: ["post"] },
		body: new URLSearchParams({
			grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
			assertion: `${unsignedToken}.${encodeBase64Url(new Uint8Array(signature))}`,
		}),
	});
	const token = oauthResponseSchema.parse(await response.json());
	return { accessToken: token.access_token, projectId: account.project_id };
}

// Only the token itself may cost somebody the registration. A 400 about anything
// else is our own mistake and would otherwise sign off every phone at once.
function tokenIsGone(body: unknown): boolean {
	const parsed = fcmErrorSchema.safeParse(body);
	if (!parsed.success) return false;
	return (parsed.data.error.details ?? []).some(
		(detail) =>
			detail.errorCode === "UNREGISTERED" ||
			(detail.fieldViolations ?? []).some(
				(violation) => violation.field === "message.token",
			),
	);
}

export async function sendFcm(input: FcmSendInput): Promise<"sent" | "gone"> {
	const { notification_id: id, recipient_id: recipientId, title, body, url } = input.message;
	try {
		await ky.post(
			`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(input.projectId)}/messages:send`,
			{
				timeout: 10_000,
				retry: { limit: 2, methods: ["post"], statusCodes: [429, 500, 502, 503, 504] },
				headers: { authorization: `Bearer ${input.accessToken}` },
				json: {
					message: {
						token: input.deviceToken,
						notification: { title, body },
						// The phone may have changed hands: the app compares the receiver.
						data: { url, notificationId: id, recipientId },
						// The id replaces a copy that a retry may have sent twice.
						android: { priority: "HIGH", notification: { tag: id } },
						apns: {
							headers: { "apns-collapse-id": id },
							payload: { aps: { sound: "default" } },
						},
					},
				},
			},
		);
		return "sent";
	} catch (error) {
		if (
			error instanceof HTTPError &&
			tokenIsGone(await error.response.json().catch(() => null))
		) {
			return "gone";
		}
		throw error;
	}
}
