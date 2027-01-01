import {
	parsePushRequest,
	type PushAuthorizer,
	type PushDispatcher,
	PushNotConfiguredError,
} from "./push_contract.ts";

const responseHeaders = {
	"access-control-allow-origin": "*",
	"access-control-allow-headers":
		"authorization, x-client-info, apikey, content-type",
	"content-type": "application/json",
	"cache-control": "no-store",
} as const;

type PushHandlerDependencies = {
	readonly authorizer: PushAuthorizer;
	readonly connect: () => Promise<PushDispatcher>;
};

function jsonResponse(body: object, status: number): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: responseHeaders,
	});
}

function hiddenDenialResponse(): Response {
	return jsonResponse({ error: "not_found" }, 404);
}

function bearerToken(request: Request): string | null {
	const authorization = request.headers.get("authorization");
	const match = authorization?.match(/^Bearer ([A-Za-z0-9._~-]+)$/u);
	return match?.[1] ?? null;
}

async function parseRequestBody(request: Request): Promise<unknown | null> {
	try {
		return await request.json();
	} catch (error) {
		if (error instanceof SyntaxError || error instanceof TypeError) return null;
		throw error;
	}
}

async function deliver(
	dependencies: PushHandlerDependencies,
	accessToken: string,
	tripId: Parameters<PushAuthorizer["claim"]>[1],
): Promise<Response> {
	const actorId = await dependencies.authorizer.identify(accessToken);
	if (actorId === null) return hiddenDenialResponse();
	// Connect first: what is claimed cannot be claimed again, so nothing is taken
	// while there is no way to deliver it.
	const dispatcher = await dependencies.connect();
	const outcome = await dependencies.authorizer.claim(actorId, tripId);
	switch (outcome.kind) {
		case "denied":
			return hiddenDenialResponse();
		case "claimed":
			if (outcome.messages.length > 0) {
				await dispatcher.dispatch(outcome.messages);
			}
			return jsonResponse({ accepted: true }, 202);
		default: {
			const exhaustive: never = outcome;
			throw new TypeError(`unsupported_claim_outcome:${String(exhaustive)}`);
		}
	}
}

export function createPushHandler(
	dependencies: PushHandlerDependencies,
): (request: Request) => Promise<Response> {
	return async (request) => {
		if (request.method === "OPTIONS") {
			return new Response(null, { status: 204, headers: responseHeaders });
		}
		if (request.method !== "POST") {
			return jsonResponse({ error: "method_not_allowed" }, 405);
		}
		const accessToken = bearerToken(request);
		if (accessToken === null) return hiddenDenialResponse();
		const input = parsePushRequest(await parseRequestBody(request));
		if (input === null) {
			return jsonResponse({ error: "invalid_request" }, 400);
		}

		try {
			return await deliver(dependencies, accessToken, input.tripId);
		} catch (error) {
			// no-excuse-ok: catch — provider details and credentials stay server-side.
			if (error instanceof PushNotConfiguredError) {
				console.error(`send_push_not_configured:${error.reason}`);
				return jsonResponse({ error: "push_not_configured" }, 503);
			}
			console.error(
				`send_push_failed:${error instanceof Error ? error.name : "unknown"}`,
			);
			return jsonResponse({ error: "service_unavailable" }, 503);
		}
	};
}
