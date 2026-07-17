import { createSupabaseReceiptOcrClient } from "../../functions/ocr-receipt/receipt_ocr_supabase_adapter.ts";
import { OcrVisionUnavailableError } from "../../functions/ocr-receipt/receipt_ocr_domain.ts";

const environmentKeys = ["SUPABASE_URL", "SUPABASE_ANON_KEY"] as const;

type EnvironmentSnapshot = {
	readonly SUPABASE_URL: string | undefined;
	readonly SUPABASE_ANON_KEY: string | undefined;
};

function snapshotEnvironment(): EnvironmentSnapshot {
	return {
		SUPABASE_URL: Deno.env.get("SUPABASE_URL"),
		SUPABASE_ANON_KEY: Deno.env.get("SUPABASE_ANON_KEY"),
	};
}

function restoreEnvironment(snapshot: EnvironmentSnapshot): void {
	for (const key of environmentKeys) {
		const value = snapshot[key];
		if (value === undefined) Deno.env.delete(key);
		else Deno.env.set(key, value);
	}
}

Deno.test("Deno OCR adapter resolves its runtime dependency and fails closed without config", () => {
	const snapshot = snapshotEnvironment();
	try {
		for (const key of environmentKeys) Deno.env.delete(key);
		let error: unknown = null;
		try {
			createSupabaseReceiptOcrClient("test-token");
		} catch (caught) {
			error = caught;
		}
		if (!(error instanceof OcrVisionUnavailableError)) {
			throw new Error("deno_adapter_missing_config_did_not_fail_closed");
		}
	} finally {
		restoreEnvironment(snapshot);
	}
});

Deno.test("Deno OCR adapter constructs its client under explicit local config", () => {
	const snapshot = snapshotEnvironment();
	try {
		Deno.env.set("SUPABASE_URL", "http://127.0.0.1:54321");
		Deno.env.set("SUPABASE_ANON_KEY", "test-anon-key");
		const client = createSupabaseReceiptOcrClient("test-token");
		if (
			typeof client.hasValidSession !== "function" ||
			typeof client.findAuthorizedReceipt !== "function" ||
			typeof client.downloadObject !== "function"
		) {
			throw new Error("deno_adapter_client_shape_invalid");
		}
	} finally {
		restoreEnvironment(snapshot);
	}
});
