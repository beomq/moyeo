import { NextResponse } from "next/server";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { photoObjectPaths } from "@/data/tripRepository";
import type { Photo } from "@/lib/types";

export async function GET(
  _req: Request,
  { params }: { params: Promise<{ tripId: string }> }
) {
  const { tripId } = await params;
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return NextResponse.json([], { status: 401 });
  }

  const { data: rows, error } = await supabase
    .from("photos")
    .select("*")
    .eq("trip_id", tripId)
    .order("taken_at");

  if (error !== null) {
    return NextResponse.json([], { status: 500 });
  }
  if (!rows || rows.length === 0) {
    return NextResponse.json([]);
  }

  const paths = [...new Set(rows.flatMap(photoObjectPaths))];
  const { data: signedData, error: signErr } = await supabase.storage
    .from("trip-assets")
    .createSignedUrls(paths, 60 * 60);

  if (signErr !== null || signedData === null) {
    return NextResponse.json([], { status: 500 });
  }

  const signedUrls = new Map(
    signedData.flatMap((item) =>
      item.path !== null && item.signedUrl !== null
        ? [[item.path, item.signedUrl] as const]
        : []
    )
  );

  const photos: readonly Photo[] = rows.map((row) => ({
    id: row.id,
    tripId: row.trip_id,
    ...(row.place_id === null ? {} : { placeId: row.place_id }),
    ...(row.schedule_id === null ? {} : { scheduleId: row.schedule_id }),
    uploadedBy: row.uploaded_by,
    thumbnailUrl: signedUrls.get(row.thumbnail_url) ?? row.thumbnail_url,
    compressedUrl: signedUrls.get(row.compressed_url) ?? row.compressed_url,
    ...(row.original_url === null ? {} : {
      originalUrl: signedUrls.get(row.original_url) ?? row.original_url,
    }),
    ...(row.original_expires_at === null ? {} : { originalExpiresAt: row.original_expires_at }),
    takenAt: row.taken_at,
    fileSize: row.file_size,
  }));

  return NextResponse.json(photos);
}
