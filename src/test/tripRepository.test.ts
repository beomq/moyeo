import { describe, expect, it } from "bun:test";
import { photoObjectPaths, signedUrlFor } from "@/data/tripRepository";
import type { PhotoRow } from "@/lib/supabase/database";

const basePhotoRow: PhotoRow = {
  id: "photo-id",
  trip_id: "trip-id",
  place_id: null,
  schedule_id: null,
  uploaded_by: "user-id",
  thumbnail_url: "trips/trip-id/photos/photo-id/thumb.webp",
  compressed_url: "trips/trip-id/photos/photo-id/compressed.webp",
  original_url: null,
  original_expires_at: null,
  taken_at: "2026-06-03T00:00:00.000Z",
  file_size: 123,
  width: 100,
  height: 100,
  created_at: "2026-06-03T00:00:00.000Z"
};

describe("trip repository photo storage helpers", () => {
  it("collects only permanent photo paths after original expiry", () => {
    // Given / When
    const paths = photoObjectPaths(basePhotoRow);

    // Then
    expect(paths).toEqual([
      "trips/trip-id/photos/photo-id/thumb.webp",
      "trips/trip-id/photos/photo-id/compressed.webp"
    ]);
  });

  it("includes original path before original expiry cleanup", () => {
    // Given
    const photoRow: PhotoRow = {
      ...basePhotoRow,
      original_url: "trips/trip-id/photos/photo-id/original.heic",
      original_expires_at: "2026-06-06T00:00:00.000Z"
    };

    // When
    const paths = photoObjectPaths(photoRow);

    // Then
    expect(paths).toEqual([
      "trips/trip-id/photos/photo-id/thumb.webp",
      "trips/trip-id/photos/photo-id/compressed.webp",
      "trips/trip-id/photos/photo-id/original.heic"
    ]);
  });

  it("prefers signed private storage URL and falls back to existing path", () => {
    // Given
    const signedUrls = new Map<string, string>([["object/path.webp", "https://signed.example/object/path.webp"]]);

    // When / Then
    expect(signedUrlFor(signedUrls, "object/path.webp")).toBe("https://signed.example/object/path.webp");
    expect(signedUrlFor(signedUrls, "/public-image.svg")).toBe("/public-image.svg");
  });
});
