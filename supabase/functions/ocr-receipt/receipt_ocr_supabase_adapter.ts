import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import {
	OcrVisionUnavailableError,
	parseAuthorizedReceiptRow,
	type ReceiptOcrClient,
} from "./receipt_ocr_domain.ts";

export function createSupabaseReceiptOcrClient(
	token: string,
): ReceiptOcrClient {
	const url = Deno.env.get("SUPABASE_URL");
	const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
	if (url === undefined || anonKey === undefined) {
		throw new OcrVisionUnavailableError();
	}
	const client = createClient(url, anonKey, {
		auth: { autoRefreshToken: false, persistSession: false },
		global: { headers: { Authorization: `Bearer ${token}` } },
	});
	return {
		async hasValidSession() {
			const { data, error } = await client.auth.getUser();
			return error === null && data.user !== null;
		},
		async findAuthorizedReceipt(receiptId) {
			const { data, error } = await client
				.from("receipts")
				.select("id,trip_id,image_url")
				.eq("id", receiptId)
				.maybeSingle();
			if (error !== null) return null;
			return parseAuthorizedReceiptRow(data);
		},
		async downloadObject(path) {
			const { data, error } = await client.storage
				.from("trip-assets")
				.download(path);
			return error === null ? data : null;
		},
	};
}
