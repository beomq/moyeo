import { z } from "zod";

const routeParamsSchema = z
	.object({
		tripId: z.string().uuid(),
		receiptId: z.string().uuid(),
	})
	.strict();
const receiptRowSchema = z.object({
	id: z.string().uuid(),
	trip_id: z.string().uuid(),
	image_url: z.string().min(1),
});
const fileNameSchema = z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/u);

type ReceiptRouteParams = z.infer<typeof routeParamsSchema>;
type ReceiptRow = z.infer<typeof receiptRowSchema>;
export type ReceiptDeliveryResult =
	| { readonly kind: "delivered"; readonly bytes: Blob }
	| { readonly kind: "denied" };

type ReceiptDeliveryInput = {
	readonly routeParams: unknown;
	readonly loadReceipt: (input: ReceiptRouteParams) => Promise<unknown>;
	readonly download: (path: string) => Promise<Blob | null>;
};

function canonicalObjectPath(row: ReceiptRow): string | null {
	const segments = row.image_url.split("/");
	if (
		segments.length !== 5 ||
		segments[0] !== "trips" ||
		segments[1] !== row.trip_id ||
		segments[2] !== "receipts" ||
		segments[3] !== row.id ||
		!fileNameSchema.safeParse(segments[4]).success
	) {
		return null;
	}
	return row.image_url;
}

export async function deliverAuthorizedReceipt(
	input: ReceiptDeliveryInput,
): Promise<ReceiptDeliveryResult> {
	const routeParams = routeParamsSchema.safeParse(input.routeParams);
	if (!routeParams.success) return { kind: "denied" };
	const receipt = receiptRowSchema.safeParse(
		await input.loadReceipt(routeParams.data),
	);
	if (
		!receipt.success ||
		receipt.data.id !== routeParams.data.receiptId ||
		receipt.data.trip_id !== routeParams.data.tripId
	) {
		return { kind: "denied" };
	}
	const path = canonicalObjectPath(receipt.data);
	if (path === null) return { kind: "denied" };
	const bytes = await input.download(path);
	return bytes === null ? { kind: "denied" } : { kind: "delivered", bytes };
}

export function createReceiptDeliveryResponse(
	result: ReceiptDeliveryResult,
): Response {
	const headers = new Headers({
		"cache-control": "private, no-store, max-age=0",
		pragma: "no-cache",
		"x-content-type-options": "nosniff",
	});
	switch (result.kind) {
		case "delivered":
			headers.set(
				"content-type",
				result.bytes.type || "application/octet-stream",
			);
			return new Response(result.bytes, { status: 200, headers });
		case "denied":
			headers.set("content-type", "application/json");
			return new Response(JSON.stringify({ error: "not_found" }), {
				status: 404,
				headers,
			});
		default: {
			const impossible: never = result;
			throw new TypeError(
				`Unsupported receipt delivery result: ${String(impossible)}`,
			);
		}
	}
}
