import { z } from "https://esm.sh/zod@4.4.3";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const placeCategories = [
  "airport",
  "accommodation",
  "restaurant",
  "cafe",
  "landmark",
  "shopping",
  "transport",
  "etc"
] as const;

type PlaceCategory = (typeof placeCategories)[number];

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

function placeCategoryFromGoogleTypes(primaryType: string | undefined, types: readonly string[]): PlaceCategory {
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

const googleTextSearchPlaceSchema = z.object({
  id: z.string().optional(),
  displayName: z.object({ text: z.string().min(1) }).optional(),
  formattedAddress: z.string().optional(),
  location: z.object({
    latitude: z.number(),
    longitude: z.number()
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

const googlePlacesFieldMask = [
  "places.id",
  "places.displayName",
  "places.formattedAddress",
  "places.location",
  "places.primaryType",
  "places.types",
  "places.photos.name"
].join(",");

const googlePhotoNamePattern = /^places\/[A-Za-z0-9_-]+\/photos\/[^\/]+$/;

function isValidGooglePhotoName(name: string): boolean {
  return googlePhotoNamePattern.test(name);
}

function getApiKey(): string {
  const apiKey = Deno.env.get("GOOGLE_PLACES_API_KEY");
  if (!apiKey) {
    throw new Error("GOOGLE_PLACES_API_KEY가 설정되지 않았습니다.");
  }
  return apiKey;
}

// Deno.serve 핸들러
Deno.serve(async (req) => {
  // CORS Preflight 처리
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const url = new URL(req.url);
  const action = url.searchParams.get("action");

  try {
    const apiKey = getApiKey();

    if (action === "search") {
      if (req.method !== "POST") {
        return new Response(JSON.stringify({ error: "Method Not Allowed (Use POST)" }), {
          status: 405,
          headers: { ...corsHeaders, "Content-Type": "application/json" }
        });
      }

      const body = await req.json();
      const { query } = body;
      if (!query || typeof query !== "string" || query.trim() === "") {
        return new Response(JSON.stringify({ error: "검색어를 입력해 주세요." }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" }
        });
      }

      const cleanQuery = query.trim();
      const response = await fetch("https://places.googleapis.com/v1/places:searchText", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Goog-Api-Key": apiKey,
          "X-Goog-FieldMask": googlePlacesFieldMask
        },
        body: JSON.stringify({
          textQuery: cleanQuery,
          languageCode: "ko",
          maxResultCount: 5
        })
      });

      if (!response.ok) {
        const errText = await response.text();
        return new Response(JSON.stringify({ error: `구글 API 호출 실패: ${errText}` }), {
          status: response.status,
          headers: { ...corsHeaders, "Content-Type": "application/json" }
        });
      }

      const rawData = await response.json();
      const parsed = googleTextSearchResponseSchema.parse(rawData);

      const results = (parsed.places ?? []).map((place) => {
        const category = placeCategoryFromGoogleTypes(place.primaryType, place.types ?? []);
        return {
          name: place.displayName?.text ?? cleanQuery,
          address: place.formattedAddress ?? "",
          lat: place.location.latitude,
          lng: place.location.longitude,
          category,
          coverImage: fallbackCoverImages[category],
          photoName: place.photos?.[0]?.name ?? null
        };
      });

      return new Response(JSON.stringify({ results }), {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" }
      });
    } 
    
    if (action === "photo") {
      if (req.method !== "GET") {
        return new Response(JSON.stringify({ error: "Method Not Allowed (Use GET)" }), {
          status: 405,
          headers: { ...corsHeaders, "Content-Type": "application/json" }
        });
      }

      const name = url.searchParams.get("name");
      const maxWidthPxStr = url.searchParams.get("maxWidthPx") || "800";
      const maxWidthPx = parseInt(maxWidthPxStr, 10);

      if (!name || !isValidGooglePhotoName(name)) {
        return new Response(JSON.stringify({ error: "유효하지 않은 사진 리소스 이름입니다." }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" }
        });
      }

      const mediaUrl = new URL(`https://places.googleapis.com/v1/${name}/media`);
      mediaUrl.searchParams.set("maxWidthPx", String(maxWidthPx));
      mediaUrl.searchParams.set("skipHttpRedirect", "true");

      const response = await fetch(mediaUrl.toString(), {
        method: "GET",
        headers: {
          "X-Goog-Api-Key": apiKey
        }
      });

      if (!response.ok) {
        const errText = await response.text();
        return new Response(JSON.stringify({ error: `구글 사진 API 호출 실패: ${errText}` }), {
          status: response.status,
          headers: { ...corsHeaders, "Content-Type": "application/json" }
        });
      }

      const rawData = await response.json();
      const parsed = googlePhotoMediaResponseSchema.parse(rawData);

      // 리다이렉트 처리 또는 JSON 응답 분기
      // 클라이언트가 직접 리다이렉트를 처리하게 302 리턴
      return new Response(null, {
        status: 302,
        headers: {
          ...corsHeaders,
          "Location": parsed.photoUri
        }
      });
    }

    return new Response(JSON.stringify({ error: "지원하지 않는 Action입니다. (search 또는 photo를 사용하세요.)" }), {
      status: 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" }
    });

  } catch (error) {
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : "Internal Server Error" }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" }
    });
  }
});
