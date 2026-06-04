import ky, { HTTPError } from "ky";
import { z } from "zod";
import { fallbackCoverImageForCategory, placeCategoryFromGoogleTypes, type PlaceSearchResult } from "./placeSearch";

const googleTextSearchPlaceSchema = z.object({
  id: z.string().optional(),
  displayName: z.object({ text: z.string().min(1) }).optional(),
  formattedAddress: z.string().optional(),
  location: z.object({
    latitude: z.number().min(-90).max(90),
    longitude: z.number().min(-180).max(180)
  }),
  primaryType: z.string().optional(),
  types: z.array(z.string()).optional()
});

const googleTextSearchResponseSchema = z.object({
  places: z.array(googleTextSearchPlaceSchema).optional()
});

type GoogleTextSearchPlace = z.infer<typeof googleTextSearchPlaceSchema>;

type SearchGooglePlacesInput = {
  readonly query: string;
  readonly languageCode?: string;
  readonly maxResultCount?: number;
};

export class GooglePlacesConfigError extends Error {
  constructor() {
    super("GOOGLE_PLACES_API_KEY is not configured.");
    this.name = "GooglePlacesConfigError";
  }
}

export class GooglePlacesRequestError extends Error {
  constructor(readonly statusCode: number, readonly detail: string) {
    super(`Google Places request failed with HTTP ${statusCode}: ${detail}`);
    this.name = "GooglePlacesRequestError";
  }
}

const googlePlacesFieldMask = [
  "places.id",
  "places.displayName",
  "places.formattedAddress",
  "places.location",
  "places.primaryType",
  "places.types"
].join(",");

function readGooglePlacesApiKey(): string {
  const apiKey = process.env['GOOGLE_PLACES_API_KEY'];
  if (apiKey === undefined || apiKey.trim().length === 0) {
    throw new GooglePlacesConfigError();
  }
  return apiKey;
}

function placeName(place: GoogleTextSearchPlace, fallback: string): string {
  return place.displayName?.text ?? fallback;
}

function mapGooglePlace(place: GoogleTextSearchPlace, fallbackName: string): PlaceSearchResult {
  const category = placeCategoryFromGoogleTypes(place.primaryType, place.types ?? []);
  return {
    name: placeName(place, fallbackName),
    address: place.formattedAddress ?? "",
    lat: place.location.latitude,
    lng: place.location.longitude,
    category,
    coverImage: fallbackCoverImageForCategory(category)
  };
}

async function googleErrorDetail(error: HTTPError): Promise<string> {
  try {
    const body = await error.response.text();
    return body.length > 0 ? body : error.message;
  } catch (cause) {
    if (cause instanceof Error) {
      return cause.message;
    }
    return error.message;
  }
}

export async function searchGooglePlaces(input: SearchGooglePlacesInput): Promise<readonly PlaceSearchResult[]> {
  const query = input.query.trim();
  if (query.length === 0) {
    return [];
  }

  try {
    const response = await ky
      .post("https://places.googleapis.com/v1/places:searchText", {
        json: {
          textQuery: query,
          languageCode: input.languageCode ?? "ko",
          maxResultCount: input.maxResultCount ?? 5
        },
        headers: {
          "X-Goog-Api-Key": readGooglePlacesApiKey(),
          "X-Goog-FieldMask": googlePlacesFieldMask
        },
        timeout: 8_000,
        retry: { limit: 1 }
      })
      .json<unknown>();

    const parsed = googleTextSearchResponseSchema.parse(response);
    return (parsed.places ?? []).map((place) => mapGooglePlace(place, query));
  } catch (error) {
    if (error instanceof HTTPError) {
      throw new GooglePlacesRequestError(error.response.status, await googleErrorDetail(error));
    }
    throw error;
  }
}
