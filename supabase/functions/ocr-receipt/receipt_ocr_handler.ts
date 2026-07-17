import {
	canonicalReceiptObjectPath,
	OcrVisionUnavailableError,
	parseReceiptOcrRequest,
	parseReceiptOcrText,
	type ReceiptOcrClient,
} from "./receipt_ocr_domain.ts";

export type { ReceiptOcrClient } from "./receipt_ocr_domain.ts";

type ReceiptOcrDependencies = {
	readonly createClient: (token: string) => ReceiptOcrClient;
	readonly recognizeText: (bytes: Uint8Array) => Promise<string>;
};

function jsonResponse(body: object, status: number): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: {
			"content-type": "application/json",
			"cache-control": "no-store",
		},
	});
}

function notFoundResponse(): Response {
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

export function createReceiptOcrHandler(
	dependencies: ReceiptOcrDependencies,
): (request: Request) => Promise<Response> {
	return async (request) => {
		if (request.method !== "POST")
			return jsonResponse({ error: "method_not_allowed" }, 405);
		const token = bearerToken(request);
		if (token === null) return notFoundResponse();
		const parsed = parseReceiptOcrRequest(await parseRequestBody(request));
		if (parsed === null) return jsonResponse({ error: "invalid_request" }, 400);
		const client = dependencies.createClient(token);
		if (!(await client.hasValidSession())) return notFoundResponse();
		const receipt = await client.findAuthorizedReceipt(parsed.receiptId);
		if (receipt === null) return notFoundResponse();
		const objectPath = canonicalReceiptObjectPath(receipt);
		if (objectPath === null) return notFoundResponse();
		const object = await client.downloadObject(objectPath);
		if (object === null) return notFoundResponse();
		try {
			const text = await dependencies.recognizeText(
				new Uint8Array(await object.arrayBuffer()),
			);
			return text.length === 0
				? jsonResponse({ error: "empty_ocr_text" }, 422)
				: jsonResponse(parseReceiptOcrText(text), 200);
		} catch (error) {
			if (error instanceof OcrVisionUnavailableError)
				return jsonResponse({ error: "service_unavailable" }, 503);
			throw error;
		}
	};
}
