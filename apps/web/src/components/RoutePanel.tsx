import { buildGoogleMapsDirectionsUrl, limitStopsForGoogleMaps } from "@/lib/routes";
import type { Place, RouteStop, ScheduleItem } from "@/lib/types";

type RoutePanelProps = {
  readonly places: readonly Place[];
  readonly schedules: readonly ScheduleItem[];
};

function routeStopsFromSchedule(schedules: readonly ScheduleItem[], places: readonly Place[]): readonly RouteStop[] {
  return schedules.filter((item) => item.status === "confirmed").flatMap((item) => {
    const place = places.find((candidate) => candidate.id === item.placeId);
    if (place === undefined) {
      return [];
    }
    return [{ label: place.name, lat: place.lat, lng: place.lng }];
  });
}

export function RoutePanel({ places, schedules }: RoutePanelProps) {
  const routeStops = limitStopsForGoogleMaps(routeStopsFromSchedule(schedules, places));
  const directionsUrl = buildGoogleMapsDirectionsUrl(routeStops, "transit");

  return (
    <section className="route-panel">
      <div>
        <p className="section-kicker">좌표 기반 외부 경로</p>
        <h2>Google Maps로 넘길 오늘의 동선</h2>
        <p>장소명 대신 위도·경도를 사용하고 경유지는 9개로 제한합니다.</p>
      </div>
      <ol>
        {routeStops.map((stop) => (
          <li key={`${stop.lat}-${stop.lng}`}>{stop.label}</li>
        ))}
      </ol>
      {directionsUrl === null ? (
        <p className="muted">경로를 만들려면 좌표가 있는 장소가 2개 이상 필요합니다.</p>
      ) : (
        <a className="button button--dark" href={directionsUrl} target="_blank" rel="noreferrer">
          Google Maps에서 열기
        </a>
      )}
    </section>
  );
}
