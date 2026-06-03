import { describe, expect, it } from "bun:test";
import { buildGoogleMapsDirectionsUrl, limitStopsForGoogleMaps } from "@/lib/routes";
import type { RouteStop } from "@/lib/types";

function stop(index: number): RouteStop {
  return { label: `Stop ${index}`, lat: 35 + index, lng: 139 + index };
}

describe("routes", () => {
  it("returns null when fewer than two coordinate stops exist", () => {
    // Given
    const stops = [stop(1)];

    // When
    const result = buildGoogleMapsDirectionsUrl(stops, "transit");

    // Then
    expect(result).toBeNull();
  });

  it("builds a coordinate-only Google Maps URL", () => {
    // Given
    const stops = [stop(1), stop(2), stop(3)];

    // When
    const result = buildGoogleMapsDirectionsUrl(stops, "walking");

    // Then
    expect(result).toContain("origin=36.000000%2C140.000000");
    expect(result).toContain("destination=38.000000%2C142.000000");
    expect(result).toContain("waypoints=37.000000%2C141.000000");
    expect(result).toContain("travelmode=walking");
  });

  it("limits route to origin, nine waypoints, and destination", () => {
    // Given
    const stops = Array.from({ length: 14 }, (_value, index) => stop(index));

    // When
    const limited = limitStopsForGoogleMaps(stops);

    // Then
    expect(limited).toHaveLength(11);
    expect(limited[0]?.label).toBe("Stop 0");
    expect(limited.at(-1)?.label).toBe("Stop 13");
  });
});
