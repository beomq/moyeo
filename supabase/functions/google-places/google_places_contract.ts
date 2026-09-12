export const quotaKinds = ["search", "photo"] as const;
export type QuotaKind = (typeof quotaKinds)[number];

export const placeCategories = [
	"airport",
	"accommodation",
	"restaurant",
	"cafe",
	"landmark",
	"shopping",
	"transport",
	"etc",
] as const;
export type PlaceCategory = (typeof placeCategories)[number];

export type GooglePlace = {
	readonly name: string;
	readonly address: string;
	readonly lat: number;
	readonly lng: number;
	readonly category: PlaceCategory;
	readonly coverImage: string;
	readonly photoName: string | null;
	readonly provider?: "google_places";
	readonly providerPlaceId?: string;
	readonly countryIso2?: string | null;
	readonly admin1Name?: string | null;
	readonly cityName?: string | null;
};

export type SearchKind = "place" | "city";

export type SearchContext = {
	readonly tripId: string;
	readonly stopId?: string;
	readonly cityId?: string;
};

export type ResolvedSearchContext = {
	readonly searchContext: SearchContext;
	readonly latitude: number | null;
	readonly longitude: number | null;
};

export type GoogleSearchOptions = {
	readonly searchKind: SearchKind;
	readonly includedType?: "locality";
	readonly locationBias?: {
		readonly circle: {
			readonly center: { readonly latitude: number; readonly longitude: number };
			readonly radius: 50_000;
		};
	};
};

export type SearchInput = {
	readonly query: string;
	readonly maxResultCount: number;
	readonly searchKind?: SearchKind;
	readonly context?: SearchContext;
};

export type PhotoInput = {
	readonly name: string;
	readonly width: number;
	readonly expiry: number;
	readonly nonce: string;
	readonly signature: string;
};

export type SignInput = {
	readonly names: readonly string[];
	readonly width: number;
};

const photoNamePattern = /^places\/[A-Za-z0-9_-]{1,256}\/photos\/[A-Za-z0-9_-]{1,512}$/u;
const noncePattern = /^[a-f0-9]{32}$/u;
const signaturePattern = /^[A-Za-z0-9_-]{43}$/u;

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
	return typeof value === "object" && value !== null && !Array.isArray(value);
}

const uuidPattern =
	/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;

function parseSearchContext(value: unknown): SearchContext | null {
	if (!isRecord(value)) return null;
	const keys = Object.keys(value);
	if (keys.some((key) => key !== "tripId" && key !== "stopId" && key !== "cityId"))
		return null;
	if (typeof value.tripId !== "string" || !uuidPattern.test(value.tripId)) return null;
	if (
		(value.stopId !== undefined &&
			(typeof value.stopId !== "string" || !uuidPattern.test(value.stopId))) ||
		(value.cityId !== undefined &&
			(typeof value.cityId !== "string" || !uuidPattern.test(value.cityId)))
	) {
		return null;
	}
	return {
		tripId: value.tripId,
		...(value.stopId === undefined ? {} : { stopId: value.stopId }),
		...(value.cityId === undefined ? {} : { cityId: value.cityId }),
	};
}

export function parseSearchInput(value: unknown): SearchInput | null {
	if (!isRecord(value)) return null;
	const keys = Object.keys(value);
	if (
		keys.some(
			(key) =>
				key !== "query" &&
				key !== "maxResultCount" &&
				key !== "searchKind" &&
				key !== "context",
		)
	) {
		return null;
	}
	const query = value.query;
	const count = value.maxResultCount ?? 5;
	const searchKind = value.searchKind;
	const context = value.context === undefined ? undefined : parseSearchContext(value.context);
	if (
		typeof query !== "string" ||
		typeof count !== "number" ||
		!Number.isInteger(count) ||
		(searchKind !== undefined && searchKind !== "place" && searchKind !== "city") ||
		(value.context !== undefined && context === null)
	) {
		return null;
	}
	const trimmed = query.trim();
	return trimmed.length >= 1 && trimmed.length <= 100 && count >= 1 && count <= 10
		? {
			query: trimmed,
			maxResultCount: count,
			...(searchKind === undefined ? {} : { searchKind }),
			...(context === undefined || context === null ? {} : { context }),
		}
		: null;
}

export function parseSignInput(value: unknown): SignInput | null {
	if (!isRecord(value)) return null;
	const keys = Object.keys(value);
	if (keys.some((key) => key !== "names" && key !== "width")) return null;
	const names = value.names;
	const width = value.width ?? 800;
	if (
		!Array.isArray(names) ||
		names.length < 1 ||
		names.length > 20 ||
		typeof width !== "number" ||
		!Number.isInteger(width) ||
		width < 64 ||
		width > 1600
	) {
		return null;
	}
	const unique = new Set<string>();
	for (const name of names) {
		if (typeof name !== "string" || !photoNamePattern.test(name)) return null;
		unique.add(name);
	}
	return { names: [...unique], width };
}

function parseCanonicalInteger(value: string | null): number | null {
	if (value === null || !/^[1-9][0-9]*$/u.test(value)) return null;
	const parsed = Number(value);
	return Number.isSafeInteger(parsed) ? parsed : null;
}

export function parsePhotoInput(url: URL): PhotoInput | null {
	const permitted = new Set(["action", "name", "width", "expiry", "nonce", "signature"]);
	if ([...url.searchParams.keys()].some((key) => !permitted.has(key))) return null;
	const name = url.searchParams.get("name");
	const width = parseCanonicalInteger(url.searchParams.get("width"));
	const expiry = parseCanonicalInteger(url.searchParams.get("expiry"));
	const nonce = url.searchParams.get("nonce");
	const signature = url.searchParams.get("signature");
	if (
		name === null ||
		!photoNamePattern.test(name) ||
		width === null ||
		width < 64 ||
		width > 1600 ||
		expiry === null ||
		nonce === null ||
		!noncePattern.test(nonce) ||
		signature === null ||
		!signaturePattern.test(signature)
	) {
		return null;
	}
	return { name, width, expiry, nonce, signature };
}

function arrayBuffer(bytes: Uint8Array): ArrayBuffer {
	const buffer = new ArrayBuffer(bytes.byteLength);
	new Uint8Array(buffer).set(bytes);
	return buffer;
}

function signatureMessage(
	input: Omit<PhotoInput, "signature">,
	userId: string,
): ArrayBuffer {
	return arrayBuffer(
		new TextEncoder().encode(
			`${input.name}\n${input.width}\n${input.expiry}\n${input.nonce}\n${userId}`,
		),
	);
}

function base64Url(bytes: Uint8Array): string {
	let binary = "";
	for (const byte of bytes) binary += String.fromCharCode(byte);
	return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/u, "");
}

function base64UrlBytes(value: string): ArrayBuffer | null {
	if (!signaturePattern.test(value)) return null;
	try {
		const binary = atob(value.replaceAll("-", "+").replaceAll("_", "/") + "=");
		return arrayBuffer(
			Uint8Array.from(binary, (character) => character.charCodeAt(0)),
		);
	} catch (error) {
		if (error instanceof DOMException) return null;
		throw error;
	}
}

function hmacKey(signingKey: Uint8Array): Promise<CryptoKey> {
	return crypto.subtle.importKey(
		"raw",
		arrayBuffer(signingKey),
		{ name: "HMAC", hash: "SHA-256" },
		false,
		["sign", "verify"],
	);
}

export async function signPhotoInput(
	input: Omit<PhotoInput, "signature">,
	userId: string,
	signingKey: Uint8Array,
): Promise<string> {
	const signature = await crypto.subtle.sign(
		"HMAC",
		await hmacKey(signingKey),
		signatureMessage(input, userId),
	);
	return base64Url(new Uint8Array(signature));
}

export async function hasValidPhotoSignature(
	input: PhotoInput,
	userId: string,
	signingKey: Uint8Array,
): Promise<boolean> {
	const signature = base64UrlBytes(input.signature);
	if (signature === null) return false;
	return crypto.subtle.verify(
		"HMAC",
		await hmacKey(signingKey),
		signature,
		signatureMessage(input, userId),
	);
}
