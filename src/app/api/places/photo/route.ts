import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { GooglePlacesConfigError, GooglePlacesRequestError, fetchGooglePlacePhotoUri } from "@/lib/googlePlaces";

const photoQuerySchema = z.object({
  name: z.string().trim().min(1).max(512),
  maxWidthPx: z.coerce.number().int().min(1).max(1600).default(800)
});

export async function GET(request: NextRequest): Promise<NextResponse> {
  const parsed = photoQuerySchema.safeParse({
    name: request.nextUrl.searchParams.get("name") ?? "",
    maxWidthPx: request.nextUrl.searchParams.get("maxWidthPx") ?? undefined
  });

  if (!parsed.success) {
    return NextResponse.json({ error: "사진 정보를 확인할 수 없습니다." }, { status: 400 });
  }

  try {
    const photoUri = await fetchGooglePlacePhotoUri(parsed.data.name, parsed.data.maxWidthPx);
    // 실제 이미지 URL(googleusercontent)로 리다이렉트. 키는 서버에만 존재하고 노출되지 않는다.
    return NextResponse.redirect(photoUri, 302);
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
