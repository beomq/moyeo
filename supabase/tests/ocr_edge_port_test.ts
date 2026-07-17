import { describe, expect, it } from "bun:test";
import { resolveOcrEdgePort } from "../functions/ocr-receipt/edge_server_options.ts";

describe("Todo 8 OCR Edge port", () => {
	it("uses a valid explicit local Edge port and rejects malformed values", () => {
		// Given
		const valid = new Map<string, string | undefined>([["PORT", "18080"]]);
		const malformed = new Map<string, string | undefined>([["PORT", "zero"]]);

		// When
		const selected = resolveOcrEdgePort(valid);
		const invalid = () => resolveOcrEdgePort(malformed);

		// Then
		expect(selected).toBe(18080);
		expect(throwsPortError(invalid)).toBe(true);
	});
});

function throwsPortError(action: () => number): boolean {
	try {
		action();
		return false;
	} catch (error) {
		return error instanceof TypeError;
	}
}
