import { NextResponse } from "next/server";
import {
  getAuthenticatedViewerId,
  getTripWorkspace,
  TripRepositoryError,
} from "@/data/tripRepository";
import { privateNoStoreHeaders } from "@/lib/privateResponseHeaders";
import { validateViewerScopedTripRoute } from "@/lib/workspaceRouteBoundary";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const fetchCache = "force-no-store";

export async function GET(
  request: Request,
  { params }: { params: Promise<{ tripId: string }> }
) {
  const routeParams = await params;
  const authenticatedViewerId = await getAuthenticatedViewerId();
  const route = validateViewerScopedTripRoute({
    authenticatedViewerId,
    routeParams,
    payloadViewerId: request.headers.get("x-moyeo-viewer-id"),
  });
  if (route.kind === "denied") {
    return NextResponse.json({ error: "not_found" }, { status: 404, headers: privateNoStoreHeaders });
  }
  try {
    const workspace = await getTripWorkspace(
      route.request.viewerId,
      route.request.tripId,
    );
    return NextResponse.json(
      { viewerId: route.request.viewerId, workspace },
      { status: workspace === null ? 404 : 200, headers: privateNoStoreHeaders },
    );
  } catch (error) {
    if (error instanceof TripRepositoryError) {
      return NextResponse.json({ error: "not_found" }, { status: 404, headers: privateNoStoreHeaders });
    }
    throw error;
  }
}
