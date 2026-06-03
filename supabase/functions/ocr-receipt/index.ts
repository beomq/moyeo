import ky from "https://esm.sh/ky@2.0.2";
import { z } from "https://esm.sh/zod@4.4.3";

const requestSchema = z.object({
  imageBase64: z.string().min(1).optional(),
  imageUri: z.string().url().optional(),
  ocrText: z.string().min(1).optional()
});

type ReceiptOcrCandidates = {
  readonly storeName: string | null;
  readonly date: string | null;
  readonly totalAmount: number | null;
  readonly text: string;
};

type VisionAnnotateResponse = {
  readonly responses?: readonly {
    readonly fullTextAnnotation?: { readonly text?: string };
    readonly textAnnotations?: readonly { readonly description?: string }[];
  }[];
};

const totalKeywords = ["합계", "총액", "결제금액", "total", "amount", "合計", "税込", "お会計"] as const;

class OcrFunctionError extends Error {
  constructor(readonly code: string) {
    super(code);
    this.name = "OcrFunctionError";
  }
}

function jsonResponse(body: object, status: number): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function normalizedLines(text: string): readonly string[] {
  return text.split(/\r?\n/u).map((line) => line.trim()).filter((line) => line.length > 0);
}

function parseDateCandidate(text: string): string | null {
  const match = text.match(/(20\d{2})[-/.년年\s]*(\d{1,2})[-/.월月\s]*(\d{1,2})/u);
  if (match === null) return null;
  const year = match[1];
  const month = match[2]?.padStart(2, "0");
  const day = match[3]?.padStart(2, "0");
  return year === undefined || month === undefined || day === undefined ? null : `${year}-${month}-${day}`;
}

function parseMoneyValue(text: string): number | null {
  const matches = [...text.matchAll(/(?:₩|¥|円|KRW|JPY)?\s*([0-9]{1,3}(?:[,，][0-9]{3})+|[0-9]+)(?:\.\d{1,2})?/giu)];
  const values = matches
    .map((match) => match[1])
    .filter((value): value is string => value !== undefined)
    .map((value) => Number(value.replaceAll(/[，,]/gu, "")))
    .filter((value) => Number.isFinite(value) && value > 0);
  return values.length === 0 ? null : Math.max(...values);
}

function parseReceiptOcrText(text: string): ReceiptOcrCandidates {
  const lines = normalizedLines(text);
  const totalLine = lines.find((line) => totalKeywords.some((keyword) => line.toLowerCase().includes(keyword.toLowerCase())));
  const storeName = lines.find((line) => parseDateCandidate(line) === null && parseMoneyValue(line) === null) ?? null;
  return {
    storeName,
    date: parseDateCandidate(text),
    totalAmount: totalLine === undefined ? parseMoneyValue(lines.filter((line) => parseDateCandidate(line) === null).join("\n")) : parseMoneyValue(totalLine),
    text
  };
}

async function callVisionApi(input: { readonly imageBase64?: string; readonly imageUri?: string }): Promise<string> {
  const apiKey = Deno.env.get("GOOGLE_VISION_API_KEY");
  if (apiKey === undefined) {
    throw new OcrFunctionError("missing_google_vision_api_key");
  }
  const image = input.imageBase64 === undefined ? { source: { imageUri: input.imageUri } } : { content: input.imageBase64 };
  const response = await ky
    .post(`https://vision.googleapis.com/v1/images:annotate?key=${apiKey}`, {
      json: {
        requests: [
          {
            image,
            features: [{ type: "TEXT_DETECTION" }],
            imageContext: { languageHints: ["ko", "ja", "en"] }
          }
        ]
      },
      timeout: 20_000
    })
    .json<VisionAnnotateResponse>();
  return response.responses?.[0]?.fullTextAnnotation?.text ?? response.responses?.[0]?.textAnnotations?.[0]?.description ?? "";
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }
  const parsed = requestSchema.safeParse(await request.json());
  if (!parsed.success) {
    return jsonResponse({ error: "invalid_request" }, 400);
  }
  const text = parsed.data.ocrText ?? await callVisionApi({ imageBase64: parsed.data.imageBase64, imageUri: parsed.data.imageUri });
  if (text.length === 0) {
    return jsonResponse({ error: "empty_ocr_text" }, 422);
  }
  return jsonResponse(parseReceiptOcrText(text), 200);
});
