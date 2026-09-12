import { z } from "https://esm.sh/zod@4.4.3";
import {
	placeCategories,
	type GooglePlace,
	type GoogleSearchOptions,
	type PlaceCategory,
} from "./google_places_contract.ts";

const fallbackCoverImages: Record<PlaceCategory, string> = {
	airport: "https://images.unsplash.com/photo-1542438408-abb260104ef3?q=80&w=400",
	accommodation: "https://images.unsplash.com/photo-1566073771259-6a8506099945?q=80&w=400",
	restaurant: "https://images.unsplash.com/photo-1517248135467-4c7edcad34c4?q=80&w=400",
	cafe: "https://images.unsplash.com/photo-1501339847302-ac426a4a7cbb?q=80&w=400",
	landmark: "https://images.unsplash.com/photo-1493976040374-85c8e12f0c0e?q=80&w=400",
	shopping: "https://images.unsplash.com/photo-1578916171728-46686eac8d58?q=80&w=400",
	transport: "https://images.unsplash.com/photo-1544620347-c4fd4a3d5957?q=80&w=400",
	etc: "https://images.unsplash.com/photo-1506012787146-f92b2d7d6d96?q=80&w=400",
};

const addressComponentSchema = z.object({
	longText: z.string().optional(),
	shortText: z.string().optional(),
	types: z.array(z.string()),
});

const placeSchema = z.object({
	id: z.string().min(1),
	displayName: z.object({ text: z.string().min(1) }).optional(),
	formattedAddress: z.string().optional(),
	location: z.object({ latitude: z.number(), longitude: z.number() }),
	primaryType: z.string().optional(),
	types: z.array(z.string()).optional(),
	addressComponents: z.array(addressComponentSchema).optional(),
	photos: z
		.array(
			z.object({
				name: z
					.string()
					.regex(/^places\/[A-Za-z0-9_-]{1,256}\/photos\/[A-Za-z0-9_-]{1,512}$/u),
			}),
		)
		.optional(),
});
const searchResponseSchema = z.object({ places: z.array(placeSchema).optional() });
const photoResponseSchema = z.object({ photoUri: z.string().url() });
const fieldMask = [
	"places.id",
	"places.displayName",
	"places.formattedAddress",
	"places.location",
	"places.primaryType",
	"places.types",
	"places.photos.name",
	"places.addressComponents",
].join(",");

export class GooglePlacesUpstreamError extends Error {
	override readonly name = "GooglePlacesUpstreamError";

	constructor() {
		super("google_places_upstream_unavailable");
	}
}

function categoryFromTypes(
	primaryType: string | undefined,
	types: readonly string[],
): PlaceCategory {
	const candidates = [primaryType, ...types].filter(
		(candidate): candidate is string => candidate !== undefined,
	);
	const groups: Readonly<Record<PlaceCategory, readonly string[]>> = {
		airport: ["airport"],
		accommodation: ["lodging"],
		cafe: ["cafe", "coffee_shop"],
		restaurant: ["restaurant", "meal_takeaway", "meal_delivery", "food"],
		shopping: ["shopping_mall", "store", "department_store", "convenience_store"],
		transport: ["train_station", "transit_station", "bus_station", "subway_station", "taxi_stand"],
		landmark: ["tourist_attraction", "museum", "park", "place_of_worship"],
		etc: [],
	};
	return (
		placeCategories.find(
			(category) =>
				category !== "etc" &&
				groups[category].some((type) => candidates.includes(type)),
		) ?? "etc"
	);
}

async function upstreamJson(response: Response): Promise<unknown> {
	if (!response.ok) throw new GooglePlacesUpstreamError();
	try {
		return await response.json();
	} catch (error) {
		if (error instanceof SyntaxError || error instanceof TypeError)
			throw new GooglePlacesUpstreamError();
		throw error;
	}
}

function addressIdentity(
	components: readonly z.infer<typeof addressComponentSchema>[],
): Pick<GooglePlace, "countryIso2" | "admin1Name" | "cityName"> {
	const component = (type: string) =>
		components.find((candidate) => candidate.types.includes(type));
	const country = component("country")?.shortText;
	return {
		countryIso2:
			typeof country === "string" && /^[A-Z]{2}$/u.test(country) ? country : null,
		admin1Name: component("administrative_area_level_1")?.longText ?? null,
		cityName: component("locality")?.longText ?? null,
	};
}

export function createGooglePlacesUpstream(apiKey: string): {
	readonly searchGoogle: (
		query: string,
		count: number,
		options?: GoogleSearchOptions,
	) => Promise<readonly GooglePlace[]>;
	readonly fetchGooglePhoto: (name: string, width: number) => Promise<string>;
} {
	return {
		async searchGoogle(query, count, options) {
			const response = await fetch("https://places.googleapis.com/v1/places:searchText", {
				method: "POST",
				headers: {
					"content-type": "application/json",
					"x-goog-api-key": apiKey,
					"x-goog-fieldmask": fieldMask,
				},
				body: JSON.stringify({
					textQuery: query,
					languageCode: "ko",
					maxResultCount: count,
					...(options?.includedType === undefined
						? {}
						: { includedType: options.includedType }),
					...(options?.locationBias === undefined
						? {}
						: { locationBias: options.locationBias }),
				}),
				signal: AbortSignal.timeout(8_000),
			});
			const parsed = searchResponseSchema.safeParse(await upstreamJson(response));
			if (!parsed.success) throw new GooglePlacesUpstreamError();
			return (parsed.data.places ?? []).slice(0, count).map((place) => {
				const category = categoryFromTypes(place.primaryType, place.types ?? []);
				return {
					name: place.displayName?.text ?? query,
					address: place.formattedAddress ?? "",
					lat: place.location.latitude,
					lng: place.location.longitude,
					category,
					coverImage: fallbackCoverImages[category],
					photoName: place.photos?.[0]?.name ?? null,
					provider: "google_places",
					providerPlaceId: place.id,
					...addressIdentity(place.addressComponents ?? []),
				};
			});
		},
		async fetchGooglePhoto(name, width) {
			const url = new URL(`https://places.googleapis.com/v1/${name}/media`);
			url.searchParams.set("maxWidthPx", String(width));
			url.searchParams.set("skipHttpRedirect", "true");
			const response = await fetch(url, {
				headers: { "x-goog-api-key": apiKey },
				signal: AbortSignal.timeout(8_000),
			});
			const parsed = photoResponseSchema.safeParse(await upstreamJson(response));
			if (!parsed.success) throw new GooglePlacesUpstreamError();
			return parsed.data.photoUri;
		},
	};
}
