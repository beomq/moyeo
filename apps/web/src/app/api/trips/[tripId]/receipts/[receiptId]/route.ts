import { createClient } from "@supabase/supabase-js";
import {
	createReceiptDeliveryResponse,
	deliverAuthorizedReceipt,
} from "@/lib/receiptDelivery";
import { readPublicSupabaseEnv } from "@/lib/env";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import type { Database } from "@/lib/supabase/database";

export const dynamic = "force-dynamic";
export const revalidate = 0;

function bearerToken(request: Request): string | null {
	const authorization = request.headers.get("authorization");
	const match = authorization?.match(/^Bearer ([A-Za-z0-9._~-]+)$/u);
	return match?.[1] ?? null;
}

async function receiptRequestClient(request: Request) {
	const token = bearerToken(request);
	if (token === null) return createSupabaseServerClient();
	const environment = readPublicSupabaseEnv();
	if (environment === null) return null;
	return createClient<Database>(environment.url, environment.anonKey, {
		auth: { autoRefreshToken: false, persistSession: false },
		global: { headers: { Authorization: `Bearer ${token}` } },
	});
}

export async function GET(
	request: Request,
	{ params }: { params: Promise<{ tripId: string; receiptId: string }> },
): Promise<Response> {
	const client = await receiptRequestClient(request);
	if (client === null) return createReceiptDeliveryResponse({ kind: "denied" });
	const routeParams = await params;
	const result = await deliverAuthorizedReceipt({
		routeParams,
		loadReceipt: async ({ tripId, receiptId }) => {
			const { data, error } = await client
				.from("receipts")
				.select("id,trip_id,image_url")
				.eq("id", receiptId)
				.eq("trip_id", tripId)
				.maybeSingle();
			return error === null ? data : null;
		},
		download: async (path) => {
			const { data, error } = await client.storage
				.from("trip-assets")
				.download(path);
			return error === null ? data : null;
		},
	});
	return createReceiptDeliveryResponse(result);
}
