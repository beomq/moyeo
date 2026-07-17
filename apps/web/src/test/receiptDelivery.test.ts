import { describe, expect, it } from "bun:test";
import {
	createReceiptDeliveryResponse,
	deliverAuthorizedReceipt,
} from "@/lib/receiptDelivery";

const tripId = "00000000-0000-4000-8000-000000000001";
const receiptId = "00000000-0000-4000-8000-000000000002";
const objectPath = `trips/${tripId}/receipts/${receiptId}/receipt.jpg`;

describe("Todo 8 authenticated web receipt delivery", () => {
	it("streams authorized canonical bytes with private no-store headers", async () => {
		// Given
		const bytes = new Uint8Array([3, 1, 4, 1, 5]);
		const result = await deliverAuthorizedReceipt({
			routeParams: { tripId, receiptId },
			loadReceipt: async () => ({
				id: receiptId,
				trip_id: tripId,
				image_url: objectPath,
			}),
			download: async () => new Blob([bytes], { type: "image/jpeg" }),
		});

		// When
		const response = createReceiptDeliveryResponse(result);

		// Then
		expect(response.status).toBe(200);
		expect(response.headers.get("cache-control")).toBe(
			"private, no-store, max-age=0",
		);
		expect(response.headers.get("pragma")).toBe("no-cache");
		expect(response.headers.get("x-content-type-options")).toBe("nosniff");
		expect(response.headers.get("location")).toBeNull();
		expect(new Uint8Array(await response.arrayBuffer())).toEqual(bytes);
	});

	it("gives the same generic denial to another owner and an unknown receipt", async () => {
		// Given
		const denied = await deliverAuthorizedReceipt({
			routeParams: { tripId, receiptId },
			loadReceipt: async () => null,
			download: async () => new Blob(),
		});
		const unknown = await deliverAuthorizedReceipt({
			routeParams: {
				tripId,
				receiptId: "00000000-0000-4000-8000-000000000003",
			},
			loadReceipt: async () => null,
			download: async () => new Blob(),
		});

		// When
		const [deniedResponse, unknownResponse] = [
			createReceiptDeliveryResponse(denied),
			createReceiptDeliveryResponse(unknown),
		];

		// Then
		expect(deniedResponse.status).toBe(404);
		expect(await deniedResponse.text()).toBe(await unknownResponse.text());
		expect(deniedResponse.headers.get("cache-control")).toBe(
			"private, no-store, max-age=0",
		);
	});

	it("rejects external, cross-trip, and malformed object references before download", async () => {
		// Given
		const invalidRows = [
			{
				id: receiptId,
				trip_id: tripId,
				image_url: "https://example.invalid/receipt.jpg",
			},
			{
				id: receiptId,
				trip_id: "00000000-0000-4000-8000-000000000004",
				image_url: objectPath,
			},
			{
				id: receiptId,
				trip_id: tripId,
				image_url: `trips/${tripId}/receipts/${receiptId}/nested/receipt.jpg`,
			},
		] as const;
		let downloads = 0;

		// When
		const results = await Promise.all(
			invalidRows.map((row) =>
				deliverAuthorizedReceipt({
					routeParams: { tripId, receiptId },
					loadReceipt: async () => row,
					download: async () => {
						downloads += 1;
						return new Blob();
					},
				}),
			),
		);

		// Then
		expect(
			results.map((result) => createReceiptDeliveryResponse(result).status),
		).toEqual([404, 404, 404]);
		expect(downloads).toBe(0);
	});
});
