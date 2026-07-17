import { describe, expect, it } from "bun:test";
import {
	createReceiptOcrHandler,
	type ReceiptOcrClient,
} from "../functions/ocr-receipt/receipt_ocr_handler.ts";

const tripId = "00000000-0000-4000-8000-000000000011";
const receiptId = "00000000-0000-4000-8000-000000000012";
const objectPath = `trips/${tripId}/receipts/${receiptId}/receipt.jpg`;

class FakeReceiptOcrClient implements ReceiptOcrClient {
	constructor(
		readonly authenticated: boolean,
		readonly receipt: {
			readonly id: string;
			readonly trip_id: string;
			readonly image_url: string;
		} | null,
	) {}

	readonly downloadedPaths: string[] = [];

	async hasValidSession(): Promise<boolean> {
		return this.authenticated;
	}

	async findAuthorizedReceipt(): Promise<{
		readonly id: string;
		readonly trip_id: string;
		readonly image_url: string;
	} | null> {
		return this.receipt;
	}

	async downloadObject(path: string): Promise<Blob | null> {
		this.downloadedPaths.push(path);
		return new Blob([new Uint8Array([8, 6, 7, 5, 3, 0, 9])]);
	}
}

function request(
	body: unknown,
	authorization = "Bearer locally-valid-token",
): Request {
	return new Request("http://127.0.0.1/functions/v1/ocr-receipt", {
		method: "POST",
		headers: {
			"content-type": "application/json",
			authorization,
		},
		body: JSON.stringify(body),
	});
}

describe("Todo 8 OCR handler runtime-neutral boundary", () => {
	it("permits an authenticated creator receipt ID without returning an object path", async () => {
		// Given
		const client = new FakeReceiptOcrClient(true, {
			id: receiptId,
			trip_id: tripId,
			image_url: objectPath,
		});
		const handler = createReceiptOcrHandler({
			createClient: () => client,
			recognizeText: async () => "상호\n2026-01-01\n합계 1200",
		});

		// When
		const response = await handler(request({ receiptId }));
		const body = await response.text();

		// Then
		expect(response.status).toBe(200);
		expect(body).not.toContain(objectPath);
		expect(body).not.toContain(receiptId);
	});

	it("gives owner B, anonymous, and arbitrary-uri callers generic denials without download", async () => {
		// Given
		const deniedClient = new FakeReceiptOcrClient(true, null);
		const anonymousClient = new FakeReceiptOcrClient(false, null);
		const deniedHandler = createReceiptOcrHandler({
			createClient: () => deniedClient,
			recognizeText: async () => "unused",
		});
		const anonymousHandler = createReceiptOcrHandler({
			createClient: () => anonymousClient,
			recognizeText: async () => "unused",
		});

		// When
		const [owner, anonymous, arbitraryUri] = await Promise.all([
			deniedHandler(request({ receiptId })),
			anonymousHandler(request({ receiptId }, "")),
			deniedHandler(
				request({ receiptId, imageUri: "https://example.invalid/receipt.jpg" }),
			),
		]);

		// Then
		expect(owner.status).toBe(404);
		expect(anonymous.status).toBe(404);
		expect(arbitraryUri.status).toBe(400);
		expect(deniedClient.downloadedPaths).toEqual([]);
		expect(anonymousClient.downloadedPaths).toEqual([]);
	});
});
