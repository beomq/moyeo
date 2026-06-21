import { z } from "zod";
import { placeCategories, type PlaceCategory } from "./constants";

export const placeSearchResultSchema = z.object({
  name: z.string().min(1),
  address: z.string(),
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  coverImage: z.string().url(),
  category: z.enum(placeCategories),
  // 구글 Places 사진 리소스 이름(places/ID/photos/REF). 사진이 없으면 null.
  photoName: z.string().nullable()
});

// 구글 사진은 서버 프록시(/api/places/photo)로 받아온다. 키를 노출하지 않고,
// 매번 신선한 photoUri로 리다이렉트되므로 저장해 둔 커버 URL이 만료되지 않는다.
export function placePhotoProxyUrl(photoName: string, maxWidthPx = 800): string {
  return `/api/places/photo?name=${encodeURIComponent(photoName)}&maxWidthPx=${maxWidthPx}`;
}

export const placeSearchResultsSchema = z.object({
  results: z.array(placeSearchResultSchema)
});

export type PlaceSearchResult = z.infer<typeof placeSearchResultSchema>;

const fallbackCoverImages: Record<PlaceCategory, string> = {
  airport: "https://images.unsplash.com/photo-1542438408-abb260104ef3?q=80&w=400",
  accommodation: "https://images.unsplash.com/photo-1566073771259-6a8506099945?q=80&w=400",
  restaurant: "https://images.unsplash.com/photo-1517248135467-4c7edcad34c4?q=80&w=400",
  cafe: "https://images.unsplash.com/photo-1501339847302-ac426a4a7cbb?q=80&w=400",
  landmark: "https://images.unsplash.com/photo-1493976040374-85c8e12f0c0e?q=80&w=400",
  shopping: "https://images.unsplash.com/photo-1578916171728-46686eac8d58?q=80&w=400",
  transport: "https://images.unsplash.com/photo-1544620347-c4fd4a3d5957?q=80&w=400",
  etc: "https://images.unsplash.com/photo-1506012787146-f92b2d7d6d96?q=80&w=400"
};

export function fallbackCoverImageForCategory(category: PlaceCategory): string {
  return fallbackCoverImages[category];
}

export function placeCategoryFromGoogleTypes(primaryType: string | undefined, types: readonly string[]): PlaceCategory {
  const candidates = [primaryType, ...types].filter((candidate): candidate is string => candidate !== undefined);

  if (candidates.some((type) => type === "airport")) {
    return "airport";
  }
  if (candidates.some((type) => type === "lodging")) {
    return "accommodation";
  }
  if (candidates.some((type) => type === "cafe" || type === "coffee_shop")) {
    return "cafe";
  }
  if (candidates.some((type) => type === "restaurant" || type === "meal_takeaway" || type === "meal_delivery" || type === "food")) {
    return "restaurant";
  }
  if (candidates.some((type) => type === "shopping_mall" || type === "store" || type === "department_store" || type === "convenience_store")) {
    return "shopping";
  }
  if (candidates.some((type) => type === "train_station" || type === "transit_station" || type === "bus_station" || type === "subway_station" || type === "taxi_stand")) {
    return "transport";
  }
  if (candidates.some((type) => type === "tourist_attraction" || type === "museum" || type === "park" || type === "place_of_worship")) {
    return "landmark";
  }
  return "etc";
}
