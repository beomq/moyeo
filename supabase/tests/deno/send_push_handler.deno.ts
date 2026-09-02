import type {
	PushAuthorizer,
	PushDispatcher,
	PushMessage,
} from "../../functions/send-push/push_contract.ts";
import { createPushHandler } from "../../functions/send-push/push_handler.ts";

const validInput = {
	tripId: "48000000-0000-4000-8000-000000000101",
	eventType: "member_join",
	entityId: "48000000-0000-4000-8000-000000000002",
	dedupeKey: "member-joined-1",
} as const;
const pushMessage: PushMessage = {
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
		throw new TypeError("assertion_failed");
	}
}

Deno.test("denies unauthenticated callers before authorization", async () => {
	// Given
	let authorizationCalls = 0;
	const authorizer: PushAuthorizer = {
		async authorize() {
			authorizationCalls += 1;
			return { kind: "accepted", messages: [] };
		},
	};
	const handler = createPushHandler({
		authorizer,
		createDispatcher: () => ({ async dispatch() {} }),
	});

	// When
	const response = await handler(request(validInput, false));

	// Then
	assertEqual(response.status, 404);
	assertEqual(authorizationCalls, 0);
});

Deno.test("rejects caller-controlled recipients content and URL", async () => {
	// Given
	let authorizationCalls = 0;
	const handler = createPushHandler({
		authorizer: {
			async authorize() {
				authorizationCalls += 1;
				return { kind: "accepted", messages: [] };
			},
		},
		createDispatcher: () => ({ async dispatch() {} }),
	});

	// When
	const response = await handler(
		request({
			...validInput,
			userIds: [crypto.randomUUID()],
			title: "attacker title",
			body: "attacker body",
			url: "https://attacker.example",
		}),
	);

	// Then
	assertEqual(response.status, 400);
	assertEqual(authorizationCalls, 0);
});

Deno.test("uses the service dispatcher only after authorization", async () => {
	// Given
	let dispatched: readonly PushMessage[] = [];
	const dispatcher: PushDispatcher = {
		async dispatch(messages) {
			dispatched = messages;
		},
	};
	const handler = createPushHandler({
		authorizer: {
			async authorize() {
				return { kind: "accepted", messages: [pushMessage] };
			},
		},
		createDispatcher: () => dispatcher,
	});

	// When
	const response = await handler(request(validInput));

	// Then
	assertEqual(response.status, 202);
	assertEqual(dispatched, [pushMessage]);
	assertEqual(await response.json(), { accepted: true });
});

Deno.test("does not create a service dispatcher for denied events", async () => {
	// Given
	let dispatcherCreations = 0;
	const handler = createPushHandler({
		authorizer: { async authorize() { return { kind: "denied" }; } },
		createDispatcher: () => {
			dispatcherCreations += 1;
			return { async dispatch() {} };
		},
	});

	// When
	const response = await handler(request(validInput));

	// Then
	assertEqual(response.status, 404);
	assertEqual(dispatcherCreations, 0);
});

Deno.test("redacts provider and subscription failures from responses", async () => {
	// Given
	const secret = "subscription-id token provider-error";
	const handler = createPushHandler({
		authorizer: {
			async authorize() {
				return { kind: "accepted", messages: [pushMessage] };
			},
		},
		createDispatcher: () => ({
			async dispatch() {
				throw new TypeError(secret);
			},
		}),
	});

	// When
	const response = await handler(request(validInput));
	const responseText = await response.text();

	// Then
	assertEqual(response.status, 202);
	assertEqual(responseText.includes(secret), false);
	assertEqual(responseText.includes(pushMessage.recipient_id), false);
});
