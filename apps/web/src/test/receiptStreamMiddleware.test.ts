import { describe, expect, it } from "bun:test";
import { isPublicUnauthenticatedPath } from "@/lib/supabase/middleware";

const tripId = "00000000-0000-4000-8000-000000000031";
const receiptId = "00000000-0000-4000-8000-000000000032";

describe("Todo 8 receipt stream middleware boundary", () => {
	it("lets only the exact receipt stream reach its route-level authenticated authorization", () => {
		// Given
		const receiptStream = `/api/trips/${tripId}/receipts/${receiptId}`;

		// When
		const access = [
			isPublicUnauthenticatedPath(receiptStream),
			isPublicUnauthenticatedPath(`/api/trips/${tripId}/receipts/not-a-uuid`),
			isPublicUnauthenticatedPath(`/api/trips/${tripId}/photos/${receiptId}`),
		];

		// Then
		expect(access).toEqual([true, false, false]);
	});
});
