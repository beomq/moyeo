import ky from "https://esm.sh/ky@2.0.2";
import { z } from "https://esm.sh/zod@4.4.3";
import { OcrVisionUnavailableError } from "./receipt_ocr_domain.ts";

const visionResponseSchema = z.object({
	responses: z
		.array(
			z.object({
				fullTextAnnotation: z
					.object({ text: z.string().optional() })
					.optional(),
				textAnnotations: z
					.array(z.object({ description: z.string().optional() }))
					.optional(),
			}),
		)
		.optional(),
});
const officialVisionEndpoint =
	"https://vision.googleapis.com/v1/images:annotate";
const loopbackHosts = new Set(["127.0.0.1", "localhost"]);

function visionEndpoint(): string {
	const configured = Deno.env.get("OCR_VISION_ENDPOINT");
	if (configured === undefined) return officialVisionEndpoint;
	const supabaseUrl = Deno.env.get("SUPABASE_URL");
	try {
		const endpoint = new URL(configured);
		const localSupabase =
			supabaseUrl === undefined ? null : new URL(supabaseUrl);
		if (
			endpoint.protocol === "http:" &&
			loopbackHosts.has(endpoint.hostname) &&
			localSupabase !== null &&
			loopbackHosts.has(localSupabase.hostname)
		) {
			return endpoint.href;
		}
	} catch (error) {
		if (!(error instanceof TypeError)) throw error;
	}
	throw new OcrVisionUnavailableError();
}

export async function recognizeReceiptText(bytes: Uint8Array): Promise<string> {
	const apiKey = Deno.env.get("GOOGLE_VISION_API_KEY");
	if (apiKey === undefined) throw new OcrVisionUnavailableError();
	const response = await ky
		.post(visionEndpoint(), {
			json: {
				requests: [
					{
						image: { content: bytes.toBase64() },
						features: [{ type: "TEXT_DETECTION" }],
						imageContext: { languageHints: ["ko", "ja", "en"] },
					},
				],
			},
			searchParams: { key: apiKey },
			timeout: 20_000,
		})
		.json<unknown>();
	const parsed = visionResponseSchema.safeParse(response);
	if (!parsed.success) return "";
	return (
		parsed.data.responses?.[0]?.fullTextAnnotation?.text ??
		parsed.data.responses?.[0]?.textAnnotations?.[0]?.description ??
		""
	);
}
