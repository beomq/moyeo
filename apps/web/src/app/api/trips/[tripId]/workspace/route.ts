import { NextResponse } from "next/server";
import { getTripWorkspace } from "@/data/tripRepository";

export async function GET(
  _req: Request,
  { params }: { params: Promise<{ tripId: string }> }
) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId);
  if (workspace === null) {
    return NextResponse.json(null, { status: 404 });
  }
  return NextResponse.json(workspace);
}
