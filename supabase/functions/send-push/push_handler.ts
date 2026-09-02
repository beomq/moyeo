import {
	parsePushEventInput,
	type PushAuthorizer,
	type PushDispatcher,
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
	readonly createDispatcher: () => PushDispatcher;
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
		const input = parsePushEventInput(await parseRequestBody(request));
		if (input === null) {
			return jsonResponse({ error: "invalid_request" }, 400);
		}

		let outcome;
		try {
			outcome = await dependencies.authorizer.authorize(accessToken, input);
		} catch {
			// no-excuse-ok: catch — the HTTP boundary never discloses auth infrastructure details.
			return jsonResponse({ error: "service_unavailable" }, 503);
		}
		switch (outcome.kind) {
			case "denied":
				return hiddenDenialResponse();
			case "accepted":
				if (outcome.messages.length > 0) {
					try {
						await dependencies.createDispatcher().dispatch(outcome.messages);
					} catch {
						// no-excuse-ok: catch — provider details and credentials stay server-side.
						console.error("send_push_dispatch_failed");
					}
				}
				return jsonResponse({ accepted: true }, 202);
			default: {
				const exhaustive: never = outcome;
				throw new TypeError(`unsupported_push_outcome:${String(exhaustive)}`);
			}
		}
	};
}
