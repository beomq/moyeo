import {
	type ClaimOutcome,
	type PushAuthorizer,
	type PushDispatcher,
	type PushMessage,
	PushNotConfiguredError,
} from "../../functions/send-push/push_contract.ts";
import { createPushHandler } from "../../functions/send-push/push_handler.ts";

const actorId = "48000000-0000-4000-8000-000000000002";
const validInput = { tripId: "48000000-0000-4000-8000-000000000101" } as const;
const pushMessage: PushMessage = {
	notification_id: "48000000-0000-4000-8000-000000000301",
	recipient_id: "48000000-0000-4000-8000-000000000001",
	title: "server title",
	body: "server body",
	url: "/trips/48000000-0000-4000-8000-000000000101",
};

function request(body: object, authenticated = true): Request {
	return new Request("http://localhost/send-push", {
		method: "POST",
		headers: {
			"content-type": "application/json",
			...(authenticated ? { authorization: "Bearer valid.jwt.token" } : {}),
		},
		body: JSON.stringify(body),
	});
}

function assertEqual(actual: unknown, expected: unknown): void {
	if (JSON.stringify(actual) !== JSON.stringify(expected)) {
		throw new TypeError(
			`expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`,
		);
	}
}

function fixture(
	options: {
		readonly person?: string | null;
		readonly outcome?: ClaimOutcome;
		readonly connect?: () => Promise<PushDispatcher>;
		readonly dispatch?: PushDispatcher["dispatch"];
	} = {},
) {
	const steps: string[] = [];
	const dispatched: PushMessage[] = [];
	const authorizer: PushAuthorizer = {
		async identify() {
			steps.push("identify");
			return options.person === undefined ? actorId : options.person;
		},
		async claim(actor, tripId) {
			steps.push(`claim ${actor} ${tripId}`);
			return options.outcome ?? { kind: "claimed", messages: [pushMessage] };
		},
	};
	const connect = options.connect ?? (async () => {
		steps.push("connect");
		return {
			dispatch: options.dispatch ?? (async (messages: readonly PushMessage[]) => {
				dispatched.push(...messages);
			}),
		};
	});
	return { handler: createPushHandler({ authorizer, connect }), steps, dispatched };
}

Deno.test("denies unauthenticated callers before authorization", async () => {
	const { handler, steps } = fixture();

	const response = await handler(request(validInput, false));

	assertEqual(response.status, 404);
	assertEqual(steps, []);
});

Deno.test("rejects caller-controlled recipients content and URL", async () => {
	const { handler, steps } = fixture();

	const response = await handler(
		request({
			...validInput,
			userIds: [crypto.randomUUID()],
			title: "attacker title",
			body: "attacker body",
			url: "https://attacker.example",
		}),
	);

	assertEqual(response.status, 400);
	assertEqual(steps, []);
});

Deno.test("sends what the trip has waiting for the signed-in person's trip", async () => {
	const { handler, steps, dispatched } = fixture();

	const response = await handler(request(validInput));

	assertEqual(response.status, 202);
	assertEqual(await response.json(), { accepted: true });
	assertEqual(steps, ["identify", "connect", `claim ${actorId} ${validInput.tripId}`]);
	assertEqual(dispatched, [pushMessage]);
});

Deno.test("a token nobody is signed in with claims and connects nothing", async () => {
	const { handler, steps } = fixture({ person: null });

	const response = await handler(request(validInput));

	assertEqual(response.status, 404);
	assertEqual(steps, ["identify"]);
});

Deno.test("sends nothing for a trip the person is not in", async () => {
	const { handler, dispatched } = fixture({ outcome: { kind: "denied" } });

	const response = await handler(request(validInput));

	assertEqual(response.status, 404);
	assertEqual(dispatched, []);
});

Deno.test("without a Firebase key it says so and leaves everything unclaimed", async () => {
	const { handler, steps } = fixture({
		connect: async () => {
			throw new PushNotConfiguredError("missing_key");
		},
	});

	const response = await handler(request(validInput));

	assertEqual(response.status, 503);
	assertEqual(await response.json(), { error: "push_not_configured" });
	assertEqual(steps, ["identify"]);
});

Deno.test("redacts provider and subscription failures from responses", async () => {
	const secret = "subscription-id token provider-error";
	const { handler } = fixture({
		dispatch: async () => {
			throw new TypeError(secret);
		},
	});

	const response = await handler(request(validInput));
	const responseText = await response.text();

	assertEqual(response.status, 503);
	assertEqual(responseText.includes(secret), false);
	assertEqual(responseText.includes(pushMessage.recipient_id), false);
});
