import { describe, expect, it } from "bun:test";
import { chooseFirstBlob, imageDimensionsForLongEdge, normalizeExifDate } from "@/lib/photoPipeline";

describe("photo pipeline helpers", () => {
  it("keeps dimensions unchanged when source already fits long edge", () => {
    // Given
    const source = { width: 1200, height: 900, longEdge: 1920 };

    // When
    const dimensions = imageDimensionsForLongEdge(source);

    // Then
    expect(dimensions).toEqual({ width: 1200, height: 900 });
  });

  it("scales landscape dimensions by the requested long edge", () => {
    // Given
    const source = { width: 4000, height: 3000, longEdge: 1920 };

    // When
    const dimensions = imageDimensionsForLongEdge(source);

    // Then
    expect(dimensions).toEqual({ width: 1920, height: 1440 });
  });

  it("selects the first decoded HEIC blob when decoder returns multiple blobs", () => {
    // Given
    const expected = new Blob(["first"], { type: "image/jpeg" });
    const fallback = new Blob(["second"], { type: "image/jpeg" });

    // When
    const selected = chooseFirstBlob([expected, fallback]);

    // Then
    expect(selected).toBe(expected);
  });

  it("rejects empty HEIC decoder output", () => {
    // Given
    const decoded: readonly Blob[] = [];

    // When / Then
    expect(() => chooseFirstBlob(decoded)).toThrow("empty_heic_decode_result");
  });

  it("normalizes EXIF date strings that use colon separated dates", () => {
    // Given
    const exifDate = "2026:06:03 12:34:56";

    // When
    const normalized = normalizeExifDate(exifDate);

    // Then
    if (normalized === null) {
      throw new Error("expected normalized date");
    }
    expect(normalized.getFullYear()).toBe(2026);
    expect(normalized.getMonth()).toBe(5);
    expect(normalized.getDate()).toBe(3);
  });
});
