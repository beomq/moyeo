import {
  bearerToken,
  type LifecycleOutcome,
  parseLifecycleRequest,
  type PrivateLifecycleService,
} from "./lifecycle_contract.ts";

function jsonResponse(
  body: Readonly<Record<string, string>>,
  status: number,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
    },
  });
}

function hiddenDenialResponse(): Response {
  return jsonResponse({ error: "not_found" }, 404);
}

function failedResponse(): Response {
  return jsonResponse({ error: "operation_failed" }, 500);
}

async function parseRequestBody(request: Request): Promise<unknown | null> {
  try {
    return await request.json();
  } catch (error) {
    if (error instanceof SyntaxError || error instanceof TypeError) return null;
    throw error;
  }
}

function outcomeResponse(outcome: LifecycleOutcome): Response {
  switch (outcome.kind) {
    case "completed":
      return jsonResponse({ status: "completed" }, 200);
    case "denied":
      return hiddenDenialResponse();
    case "failed":
      return failedResponse();
    default: {
      const exhaustive: never = outcome;
      throw new TypeError(
        `unsupported_lifecycle_outcome:${String(exhaustive)}`,
      );
    }
  }
}

export function createPrivateLifecycleHandler(
  service: PrivateLifecycleService,
): (request: Request) => Promise<Response> {
  return async (request) => {
    if (request.method !== "POST") {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }
    const accessToken = bearerToken(request);
    if (accessToken === null) return hiddenDenialResponse();
    const input = parseLifecycleRequest(await parseRequestBody(request));
    if (input === null) return jsonResponse({ error: "invalid_request" }, 400);

    try {
      const requesterId = await service.authenticate(accessToken);
      if (requesterId === null) {
        return input.kind === "erase_account"
          ? outcomeResponse(await service.resumeAccountErasure(accessToken))
          : hiddenDenialResponse();
      }
      switch (input.kind) {
        case "delete_trip":
          return outcomeResponse(
            await service.deleteTrip({ ...input, accessToken, requesterId }),
          );
        case "erase_account":
          return outcomeResponse(
            await service.eraseAccount({
              subjectId: requesterId,
              retryCapability: accessToken,
            }),
          );
        default: {
          const exhaustive: never = input;
          throw new TypeError(
            `unsupported_lifecycle_request:${String(exhaustive)}`,
          );
        }
      }
    } catch {
      // no-excuse-ok: catch — this HTTP boundary intentionally hides infrastructure details.
      return failedResponse();
    }
  };
}
