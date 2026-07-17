import { createReceiptOcrHandler } from "./receipt_ocr_handler.ts";
import { resolveOcrEdgePort } from "./edge_server_options.ts";
import { createSupabaseReceiptOcrClient } from "./receipt_ocr_supabase_adapter.ts";
import { recognizeReceiptText } from "./receipt_ocr_text.ts";

Deno.serve(
	{ port: resolveOcrEdgePort(new Map(Object.entries(Deno.env.toObject()))) },
	createReceiptOcrHandler({
		createClient: createSupabaseReceiptOcrClient,
		recognizeText: recognizeReceiptText,
	}),
);
