import {
	type PushMessage,
	PushNotConfiguredError,
} from "../../functions/send-push/push_contract.ts";
import { connectPushDispatcher } from "../../functions/send-push/push_delivery.ts";

const first = "49000000-0000-4000-8000-000000000001";
const second = "49000000-0000-4000-8000-000000000002";
const tripUrl = "/trips/49000000-0000-4000-8000-000000000101?tab=expenses";

type Phone = { readonly id: string; readonly user_id: string; readonly endpoint: string };
type FcmAnswer = { readonly status: number; readonly body?: object };

function assertEqual(actual: unknown, expected: unknown): void {
	if (JSON.stringify(actual) !== JSON.stringify(expected)) {
		throw new TypeError(
			`expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`,
		);
	}
}

function phone(number: number, user_id: string): Phone {
	return { id: `49000000-0000-4000-8000-00000000020${number}`, user_id, endpoint: `phone-${number}` };
}

function message(number: number, recipient_id: string): PushMessage {
	return {
		notification_id: `49000000-0000-4000-8000-00000000030${number}`,
		recipient_id,
		title: "정산 요청",
		body: `notice ${number}`,
		url: tripUrl,
	};
}

async function serviceAccount(): Promise<string> {
	const pair = await crypto.subtle.generateKey(
		{
			name: "RSASSA-PKCS1-v1_5",
			modulusLength: 2048,
			publicExponent: new Uint8Array([1, 0, 1]),
			hash: "SHA-256",
		},
		true,
		["sign", "verify"],
	);
	const der = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
	return JSON.stringify({
		client_email: "push@example.invalid",
		private_key: `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...der))}\n-----END PRIVATE KEY-----\n`,
		project_id: "synthetic",
	});
}

/** Google and Supabase at the wire: what was sent, and which phones were forgotten. */
async function deliver(
	phones: readonly Phone[],
	messages: readonly PushMessage[],
	answers: Readonly<Record<string, readonly FcmAnswer[]>> = {},
) {
	const sent: { readonly token: string; readonly [key: string]: unknown }[] = [];
	const forgotten: string[] = [];
	const realFetch = globalThis.fetch;
	globalThis.fetch = async (input, init) => {
		const request = new Request(input, init);
		const url = new URL(request.url);
		if (url.hostname === "oauth2.googleapis.com") {
			return Response.json({ access_token: "synthetic" });
		}
		if (url.hostname === "fcm.googleapis.com") {
			const { message } = await request.json();
			const attempt = sent.filter((push) => push.token === message.token).length;
			sent.push(message);
			const answer = answers[message.token]?.[attempt] ?? { status: 200 };
			return Response.json(answer.body ?? {}, { status: answer.status });
		}
		if (url.pathname === "/rest/v1/push_subscriptions" && request.method === "GET") {
			const asked = url.searchParams.get("user_id") ?? "";
			return Response.json(
				phones
					.filter((row) => asked.includes(row.user_id))
					.map((row) => ({ ...row, auth: "fcm", p256dh: "fcm" })),
			);
		}
		if (url.pathname === "/rest/v1/push_subscriptions" && request.method === "DELETE") {
			forgotten.push(url.searchParams.get("id") ?? "");
			return new Response(null, { status: 204 });
		}
		throw new TypeError(`unexpected request ${request.method} ${url.hostname}`);
	};
	try {
		const dispatcher = await connectPushDispatcher({
			supabaseUrl: "http://supabase.invalid",
			serviceRoleKey: "synthetic",
			serviceAccountJson: await serviceAccount(),
			vapidPublicKey: undefined,
			vapidPrivateKey: undefined,
			vapidSubject: "mailto:push@example.invalid",
		});
		await dispatcher.dispatch(messages);
	} finally {
		globalThis.fetch = realFetch;
	}
	return { sent, forgotten };
}

Deno.test("every phone of a person gets each of his notices, and nobody else's", async () => {
	const { sent } = await deliver(
		[phone(1, first), phone(2, first), phone(3, second)],
		[message(1, first), message(2, first), message(3, second)],
	);

	assertEqual(
		sent.map((push) => `${push.token} ${(push.notification as PushMessage).body}`).sort(),
		["phone-1 notice 1", "phone-1 notice 2", "phone-2 notice 1", "phone-2 notice 2", "phone-3 notice 3"],
	);
	assertEqual(sent.find((push) => push.token === "phone-3"), {
		token: "phone-3",
		notification: { title: "정산 요청", body: "notice 3" },
		data: { url: tripUrl, notificationId: message(3, second).notification_id, recipientId: second },
		android: { priority: "HIGH", notification: { tag: message(3, second).notification_id } },
		apns: {
			headers: { "apns-collapse-id": message(3, second).notification_id },
			payload: { aps: { sound: "default" } },
		},
	});
});

Deno.test("forgets a phone only when its own token is gone", async () => {
	const unregistered = { error: { details: [{ errorCode: "UNREGISTERED" }] } };
	const badToken = {
		error: { details: [{ errorCode: "INVALID_ARGUMENT" }, { fieldViolations: [{ field: "message.token" }] }] },
	};
	const badText = {
		error: { details: [{ errorCode: "INVALID_ARGUMENT" }, { fieldViolations: [{ field: "message.notification" }] }] },
	};

	const { forgotten } = await deliver(
		[phone(1, first), phone(2, first), phone(3, first), phone(4, first)],
		[message(1, first)],
		{
			"phone-1": [{ status: 404, body: unregistered }],
			"phone-2": [{ status: 400, body: badToken }],
			"phone-3": [{ status: 400, body: badText }],
		},
	);

	assertEqual(forgotten.sort(), [`eq.${phone(1, first).id}`, `eq.${phone(2, first).id}`]);
});

Deno.test("tries a busy FCM again, and one broken phone does not hold up another", async () => {
	const { sent, forgotten } = await deliver(
		[phone(1, first), phone(2, first), phone(3, second)],
		[message(1, first), message(2, second)],
		{ "phone-1": [{ status: 503 }], "phone-2": [{ status: 403 }] },
	);

	assertEqual(sent.map((push) => push.token).sort(), ["phone-1", "phone-1", "phone-2", "phone-3"]);
	assertEqual(forgotten, []);
});

Deno.test("names a missing key and an unreadable one", async () => {
	const reasons: string[] = [];
	const good = JSON.parse(await serviceAccount());
	for (const serviceAccountJson of [
		undefined,
		"",
		"{",
		"{}",
		JSON.stringify({ ...good, private_key: good.private_key.replaceAll("\n", "\\n") }),
	]) {
		try {
			await connectPushDispatcher({
				supabaseUrl: "http://supabase.invalid",
				serviceRoleKey: "synthetic",
				serviceAccountJson,
				vapidPublicKey: undefined,
				vapidPrivateKey: undefined,
				vapidSubject: "mailto:push@example.invalid",
			});
		} catch (error) {
			if (!(error instanceof PushNotConfiguredError)) throw error;
			reasons.push(error.reason);
		}
	}

	assertEqual(reasons, [
		"missing_key",
		"missing_key",
		"unreadable_key",
		"unreadable_key",
		"unreadable_key",
	]);
});
