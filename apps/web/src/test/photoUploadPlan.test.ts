import { describe, expect, it } from "bun:test";
import { buildPhotoUploadPlan, detectPhotoInputFormat } from "@/lib/photoUploadPlan";

describe("photo upload plan", () => {
  it("detects heic from extension when browser mime type is generic", () => {
    // Given / When
    const format = detectPhotoInputFormat("IMG_0001.HEIC", "application/octet-stream");

    // Then
    expect(format).toBe("heic");
  });

  it("builds spec ordered pipeline with exif before transform", () => {
    // Given
    const uploadedAt = new Date("2026-06-03T00:00:00.000Z");

    // When
    const plan = buildPhotoUploadPlan({
      tripId: "trip-id",
      photoId: "photo-id",
      fileName: "receipt.heic",
      mimeType: "image/heic",
      uploadedAt
    });

    // Then
    expect(plan.photoId).toBe("photo-id");
    expect(plan.requiresHeicDecode).toBe(true);
    expect(plan.steps[0]).toBe("read_exif_before_transform");
    expect(plan.steps[1]).toBe("decode_heic");
    expect(plan.originalExpiresAt.toISOString()).toBe("2026-06-06T00:00:00.000Z");
    expect(plan.paths).toEqual([
      { kind: "original", path: "trips/trip-id/photos/photo-id/original.heic" },
      { kind: "compressed", path: "trips/trip-id/photos/photo-id/compressed.webp" },
      { kind: "thumbnail", path: "trips/trip-id/photos/photo-id/thumb.webp" }
    ]);
  });
});
