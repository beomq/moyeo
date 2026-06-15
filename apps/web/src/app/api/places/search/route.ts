import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { GooglePlacesConfigError, GooglePlacesRequestError, searchGooglePlaces } from "@/lib/googlePlaces";

const placeSearchQuerySchema = z.object({
  query: z.string().trim().min(1).max(120)
});

export async function GET(request: NextRequest): Promise<NextResponse> {
  const parsedQuery = placeSearchQuerySchema.safeParse({
    query: request.nextUrl.searchParams.get("query") ?? ""
  });

  if (!parsedQuery.success) {
    return NextResponse.json({ error: "검색어를 입력해 주세요." }, { status: 400 });
  }

  try {
    const results = await searchGooglePlaces({ query: parsedQuery.data.query });
    return NextResponse.json({ results });
  } catch (error) {
    if (error instanceof GooglePlacesConfigError) {
      return NextResponse.json({ error: "Google Places API 키가 설정되지 않았습니다." }, { status: 503 });
    }
    if (error instanceof GooglePlacesRequestError) {
      return NextResponse.json({ error: error.detail }, { status: error.statusCode });
    }
    throw error;
  }
}
