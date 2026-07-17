import { describe, expect, it } from "bun:test";
import {
  parseDeleteEntityFormData,
  parseEqualExpenseFormData,
  parseInviteFormData,
  parsePlaceFormData,
  parseScheduleFormData,
  parseTripDeletionFormData,
  parseTripFormData,
  parseWishlistScheduleConfirmFormData,
  parseWishlistScheduleTargetFormData,
  parseWishlistScheduleVoteFormData
} from "@/lib/formData";

function form(entries: readonly (readonly [string, string])[]): FormData {
  const formData = new FormData();
  for (const [key, value] of entries) {
    formData.append(key, value);
  }
  return formData;
}

describe("form data parsers", () => {
  it("parses trip creation form with uppercased base currency", () => {
    // Given
    const data = form([
      ["title", "Tokyo"],
      ["startDate", "2026-04-10"],
      ["endDate", "2026-04-15"],
      ["description", "Spring trip"],
      ["baseCurrency", "krw"]
    ]);

    // When
    const result = parseTripFormData(data);

    // Then
    expect(result.baseCurrency).toBe("KRW");
    expect(result.title).toBe("Tokyo");
  });

  it("parses place form coordinates and category", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["name", "Senso-ji"],
      ["lat", "35.7148"],
      ["lng", "139.7967"],
      ["category", "landmark"]
    ]);

    // When
    const result = parsePlaceFormData(data);

    // Then
    expect(result.lat).toBe(35.7148);
    expect(result.category).toBe("landmark");
  });

  it("parses schedule form with optional empty place", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["placeId", ""],
      ["title", "Free walk"],
      ["startAt", "2026-04-11T09:00"],
      ["sortOrder", "2.5"]
    ]);

    // When
    const result = parseScheduleFormData(data);

    // Then
    expect(result.placeId).toBeUndefined();
    expect(result.sortOrder).toBe(2.5);
  });

  it("parses delete entity form for safe server actions", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["id", "place-1"]
    ]);

    // When
    const result = parseDeleteEntityFormData(data);

    // Then
    expect(result).toEqual({ tripId: "tokyo-2026", id: "place-1" });
  });

  it("accepts only a UUID trip identifier for private trip deletion", () => {
    // Given
    const valid = form([["tripId", "00000000-0000-4000-8000-0000000000d9"]]);
    const malformed = form([["tripId", "not-a-trip-id"]]);

    // When / Then
    expect(parseTripDeletionFormData(valid)).toEqual({
      tripId: "00000000-0000-4000-8000-0000000000d9"
    });
    expect(() => parseTripDeletionFormData(malformed)).toThrow();
  });

  it("parses invite form with viewer-safe constraints", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["email", "friend@example.com"],
      ["expiresInDays", "7"],
      ["maxUses", "10"]
    ]);

    // When
    const result = parseInviteFormData(data);

    // Then
    expect(result).toEqual({ tripId: "tokyo-2026", email: "friend@example.com", expiresInDays: 7, maxUses: 10, role: "editor" });
  });

  it("parses equal expense with multiple participants and currency normalization", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["title", "Ramen"],
      ["totalAmount", "9600"],
      ["currency", "jpy"],
      ["fxRate", "9.1"],
      ["expenseDate", "2026-04-11"],
      ["participantIds", "u-owner"],
      ["participantIds", "u-editor"]
    ]);

    // When
    const result = parseEqualExpenseFormData(data);

    // Then
    expect(result.currency).toBe("JPY");
    expect(result.participantIds).toEqual(["u-owner", "u-editor"]);
  });

  it("parses wishlist schedule vote form into a boolean vote", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["scheduleId", "schedule-1"],
      ["vote", "false"]
    ]);

    // When
    const result = parseWishlistScheduleVoteFormData(data);

    // Then
    expect(result).toEqual({ tripId: "tokyo-2026", scheduleId: "schedule-1", vote: false });
  });

  it("parses wishlist schedule confirmation with optional empty time", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["scheduleId", "schedule-1"],
      ["date", "2026-04-11"],
      ["time", ""]
    ]);

    // When
    const result = parseWishlistScheduleConfirmFormData(data);

    // Then
    expect(result).toEqual({ tripId: "tokyo-2026", scheduleId: "schedule-1", date: "2026-04-11" });
  });

  it("parses wishlist schedule target form for delete-style actions", () => {
    // Given
    const data = form([
      ["tripId", "tokyo-2026"],
      ["scheduleId", "schedule-1"]
    ]);

    // When
    const result = parseWishlistScheduleTargetFormData(data);

    // Then
    expect(result).toEqual({ tripId: "tokyo-2026", scheduleId: "schedule-1" });
  });
});
