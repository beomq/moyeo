export const placeCategories = [
  "airport",
  "accommodation",
  "restaurant",
  "cafe",
  "landmark",
  "shopping",
  "transport",
  "etc"
] as const;

export type PlaceCategory = (typeof placeCategories)[number];

export const placeCategoryLabels: Record<PlaceCategory, string> = {
  airport: "공항",
  accommodation: "숙소",
  restaurant: "식당",
  cafe: "카페",
  landmark: "랜드마크",
  shopping: "쇼핑",
  transport: "교통",
  etc: "기타"
};

export const travelModes = ["walking", "transit", "driving"] as const;

export type TravelMode = (typeof travelModes)[number];

export const roleLabels = {
  owner: "Owner",
  editor: "Editor",
  viewer: "Viewer"
} as const;

export type TripRole = keyof typeof roleLabels;
