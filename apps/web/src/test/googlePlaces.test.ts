import { describe, expect, it } from "bun:test";
import { fallbackCoverImageForCategory, placeCategoryFromGoogleTypes, placeSearchResultSchema } from "@/lib/placeSearch";

describe("Google Places search mapping", () => {
  it("maps Google place types to app categories", () => {
    // Given
    const primaryType = "restaurant";
    const types = ["point_of_interest", "food"];

    // When
    const category = placeCategoryFromGoogleTypes(primaryType, types);

    // Then
    expect(category).toBe("restaurant");
  });

  it("prefers airport and lodging categories from type candidates", () => {
    // Given
    const airportTypes = ["point_of_interest", "airport"];
    const lodgingTypes = ["lodging", "point_of_interest"];

    // When
    const airportCategory = placeCategoryFromGoogleTypes(undefined, airportTypes);
    const lodgingCategory = placeCategoryFromGoogleTypes(undefined, lodgingTypes);

    // Then
    expect(airportCategory).toBe("airport");
    expect(lodgingCategory).toBe("accommodation");
  });

  it("parses a client-safe place search result boundary", () => {
    // Given
    const category = placeCategoryFromGoogleTypes("cafe", ["food"]);
    const candidate = {
      name: "Blue Bottle Coffee Shibuya",
      address: "1 Chome, Shibuya City, Tokyo",
      lat: 35.659,
      lng: 139.7,
      category,
      coverImage: fallbackCoverImageForCategory(category),
      photoName: null
    };

    // When
    const result = placeSearchResultSchema.parse(candidate);

    // Then
    expect(result.category).toBe("cafe");
    expect(result.coverImage).toContain("images.unsplash.com");
    expect(result.photoName).toBeNull();
  });
});
