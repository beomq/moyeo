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
  types: z.array(z.string()).optional(),
  photos: z.array(z.object({ name: z.string().min(1) })).optional()
});

const googleTextSearchResponseSchema = z.object({
  places: z.array(googleTextSearchPlaceSchema).optional()
});

const googlePhotoMediaResponseSchema = z.object({
  photoUri: z.string().url()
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
  "places.types",
  "places.photos.name"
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
    coverImage: fallbackCoverImageForCategory(category),
    photoName: place.photos?.[0]?.name ?? null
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

// 사진 리소스 이름은 반드시 구글 Places 경로(places/ID/photos/REF)여야 한다(SSRF 방지).
const googlePhotoNamePattern = /^places\/[A-Za-z0-9_-]+\/photos\/[A-Za-z0-9_-]+$/;

export function isValidGooglePhotoName(name: string): boolean {
  return googlePhotoNamePattern.test(name);
}

export async function fetchGooglePlacePhotoUri(photoName: string, maxWidthPx: number): Promise<string> {
  if (!isValidGooglePhotoName(photoName)) {
    throw new GooglePlacesRequestError(400, "유효하지 않은 사진 리소스 이름입니다.");
  }

  try {
    const response = await ky
      .get(`https://places.googleapis.com/v1/${photoName}/media`, {
        searchParams: { maxWidthPx: String(maxWidthPx), skipHttpRedirect: "true" },
        headers: { "X-Goog-Api-Key": readGooglePlacesApiKey() },
        timeout: 8_000,
        retry: { limit: 1 }
      })
      .json<unknown>();

    return googlePhotoMediaResponseSchema.parse(response).photoUri;
  } catch (error) {
    if (error instanceof HTTPError) {
      throw new GooglePlacesRequestError(error.response.status, await googleErrorDetail(error));
    }
    throw error;
  }
}
