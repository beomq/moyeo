const receiptIdPattern =
	/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;
const fileNamePattern = /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/u;
const totalKeywords = [
	"합계",
	"총액",
	"결제금액",
	"total",
	"amount",
	"合計",
	"税込",
	"お会計",
] as const;

export type AuthorizedReceiptRow = {
	readonly id: string;
	readonly trip_id: string;
	readonly image_url: string;
};

export interface ReceiptOcrClient {
	hasValidSession(): Promise<boolean>;
	findAuthorizedReceipt(
		receiptId: string,
	): Promise<AuthorizedReceiptRow | null>;
	downloadObject(path: string): Promise<Blob | null>;
}

export type ReceiptOcrCandidates = {
	readonly storeName: string | null;
	readonly date: string | null;
	readonly totalAmount: number | null;
	readonly text: string;
};

export class OcrVisionUnavailableError extends Error {
	override readonly name = "OcrVisionUnavailableError";

	constructor() {
		super("vision_unavailable");
	}
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
	return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isReceiptId(value: unknown): value is string {
	return typeof value === "string" && receiptIdPattern.test(value);
}

export function parseReceiptOcrRequest(
	value: unknown,
): { readonly receiptId: string } | null {
	if (!isRecord(value) || Object.keys(value).length !== 1) return null;
	const receiptId = value.receiptId;
	return isReceiptId(receiptId) ? { receiptId } : null;
}

export function parseAuthorizedReceiptRow(
	value: unknown,
): AuthorizedReceiptRow | null {
	if (!isRecord(value)) return null;
	const id = value.id;
	const tripId = value.trip_id;
	const imageUrl = value.image_url;
	if (
		!isReceiptId(id) ||
		!isReceiptId(tripId) ||
		typeof imageUrl !== "string" ||
		imageUrl.length === 0
	) {
		return null;
	}
	return { id, trip_id: tripId, image_url: imageUrl };
}

export function canonicalReceiptObjectPath(
	receipt: AuthorizedReceiptRow,
): string | null {
	const segments = receipt.image_url.split("/");
	if (
		segments.length !== 5 ||
		segments[0] !== "trips" ||
		segments[1] !== receipt.trip_id ||
		segments[2] !== "receipts" ||
		segments[3] !== receipt.id ||
		!fileNamePattern.test(segments[4] ?? "")
	) {
		return null;
	}
	return receipt.image_url;
}

function parseDateCandidate(text: string): string | null {
	const match = text.match(
		/(20\d{2})[-/.년年\s]*(\d{1,2})[-/.월月\s]*(\d{1,2})/u,
	);
	if (match === null) return null;
	const [year, month, day] = [match[1], match[2], match[3]];
	if (year === undefined || month === undefined || day === undefined)
		return null;
	return `${year}-${month.padStart(2, "0")}-${day.padStart(2, "0")}`;
}

function parseMoneyValue(text: string): number | null {
	const values = [
		...text.matchAll(
			/(?:₩|¥|円|KRW|JPY)?\s*([0-9]{1,3}(?:[,，][0-9]{3})+|[0-9]+)(?:\.\d{1,2})?/giu,
		),
	]
		.map((match) => match[1])
		.filter((value): value is string => value !== undefined)
		.map((value) => Number(value.replaceAll(/[，,]/gu, "")))
		.filter((value) => Number.isFinite(value) && value > 0);
	return values.length === 0 ? null : Math.max(...values);
}

export function parseReceiptOcrText(text: string): ReceiptOcrCandidates {
	const lines = text
		.split(/\r?\n/u)
		.map((line) => line.trim())
		.filter((line) => line.length > 0);
	const totalLine = lines.find((line) =>
		totalKeywords.some((keyword) =>
			line.toLowerCase().includes(keyword.toLowerCase()),
		),
	);
	return {
		storeName:
			lines.find(
				(line) =>
					parseDateCandidate(line) === null && parseMoneyValue(line) === null,
			) ?? null,
		date: parseDateCandidate(text),
		totalAmount:
			totalLine === undefined
				? parseMoneyValue(
						lines
							.filter((line) => parseDateCandidate(line) === null)
							.join("\n"),
					)
				: parseMoneyValue(totalLine),
		text,
	};
}
