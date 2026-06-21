import { describe, expect, it } from "bun:test";
import { canDownloadOriginal, groupPhotosByDate, originalExpiresAt } from "@/lib/photos";
import type { Photo } from "@/lib/types";

const photo: Photo = {
  id: "photo",
  tripId: "trip",
  uploadedBy: "owner",
  thumbnailUrl: "/thumb.webp",
  compressedUrl: "/compressed.webp",
  originalUrl: "/original.heic",
  originalExpiresAt: "2026-06-06T00:00:00.000Z",
  takenAt: "2026-06-03T12:30:00.000Z",
  fileSize: 1000
};

describe("photos", () => {
  it("sets original expiry to three days after upload", () => {
    // Given
    const uploadedAt = new Date("2026-06-03T00:00:00.000Z");

    // When
    const result = originalExpiresAt(uploadedAt);

    // Then
    expect(result.toISOString()).toBe("2026-06-06T00:00:00.000Z");
  });

  it("allows original download only before expiry", () => {
    // Given
    const beforeExpiry = new Date("2026-06-05T23:59:59.000Z");
    const afterExpiry = new Date("2026-06-06T00:00:00.000Z");

    // When / Then
    expect(canDownloadOriginal(photo, beforeExpiry)).toBe(true);
    expect(canDownloadOriginal(photo, afterExpiry)).toBe(false);
  });

  it("groups photos by taken date", () => {
    // Given
    const secondPhoto: Photo = { ...photo, id: "photo-2", takenAt: "2026-06-04T01:00:00.000Z" };

    // When
    const groups = groupPhotosByDate([photo, secondPhoto]);

    // Then
    expect(groups.get("2026-06-03")?.length).toBe(1);
    expect(groups.get("2026-06-04")?.length).toBe(1);
  });
});
