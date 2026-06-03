import type { RouteStop } from "./types";
import type { TravelMode } from "./constants";

const googleMapsDirectionsUrl = "https://www.google.com/maps/dir/";
const maxWaypointCount = 9;

function formatCoordinate(stop: RouteStop): string {
  return `${stop.lat.toFixed(6)},${stop.lng.toFixed(6)}`;
}

function modeParam(mode: TravelMode): string {
  switch (mode) {
    case "walking":
      return "walking";
    case "transit":
      return "transit";
    case "driving":
      return "driving";
  }
}

export function buildGoogleMapsDirectionsUrl(stops: readonly RouteStop[], mode: TravelMode): string | null {
  const origin = stops[0];
  const destination = stops.at(-1);
  if (stops.length < 2 || origin === undefined || destination === undefined) {
    return null;
  }

  const params = new URLSearchParams({
    api: "1",
    origin: formatCoordinate(origin),
    destination: formatCoordinate(destination),
    travelmode: modeParam(mode)
  });
  const waypoints = stops.slice(1, -1).slice(0, maxWaypointCount);
  if (waypoints.length > 0) {
    params.set("waypoints", waypoints.map(formatCoordinate).join("|"));
  }
  return `${googleMapsDirectionsUrl}?${params.toString()}`;
}

export function limitStopsForGoogleMaps(stops: readonly RouteStop[]): readonly RouteStop[] {
  if (stops.length <= maxWaypointCount + 2) {
    return stops;
  }
  const origin = stops[0];
  const destination = stops.at(-1);
  if (origin === undefined || destination === undefined) {
    return [];
  }
  return [origin, ...stops.slice(1, maxWaypointCount + 1), destination];
}
