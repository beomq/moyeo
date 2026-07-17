import { NextResponse } from "next/server";
import { createPhotoSignedUrlMap, mapPhoto } from "@/data/tripPhotoStorage";
import { TripRepositoryError } from "@/data/tripRepositoryError";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { privateNoStoreHeaders } from "@/lib/privateResponseHeaders";
import { validateViewerScopedTripRoute } from "@/lib/workspaceRouteBoundary";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const fetchCache = "force-no-store";

function deniedResponse(): NextResponse {
  return NextResponse.json(
    { error: "not_found" },
    { status: 404, headers: privateNoStoreHeaders },
  );
}

export async function GET(
  request: Request,
  { params }: { params: Promise<{ tripId: string }> },
): Promise<NextResponse> {
  const routeParams = await params;
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return deniedResponse();
  }
  const { data: authData, error: authError } = await supabase.auth.getUser();
  const route = validateViewerScopedTripRoute({
    authenticatedViewerId: authError === null ? authData.user?.id : null,
    routeParams,
    payloadViewerId: request.headers.get("x-moyeo-viewer-id"),
  });
  if (route.kind === "denied") {
    return deniedResponse();
  }
  const { data: rows, error } = await supabase
    .from("photos")
    .select("*")
    .eq("trip_id", route.request.tripId)
    .order("taken_at");
  if (error !== null || rows === null) {
    return deniedResponse();
  }
  try {
    const signedUrls = await createPhotoSignedUrlMap(supabase, rows);
    return NextResponse.json(
      {
        viewerId: route.request.viewerId,
        photos: rows.map((row) => mapPhoto(row, signedUrls)),
      },
      { headers: privateNoStoreHeaders },
    );
  } catch (error) {
    if (error instanceof TripRepositoryError) {
      return deniedResponse();
    }
    throw error;
  }
}
