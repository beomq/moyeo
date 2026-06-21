"use client";

import { useParams, notFound } from "next/navigation";
import { useTripWorkspace } from "@/lib/useTripWorkspace";
import { LeafletMap } from "@/components/LeafletMap";
import { RoutePanel } from "@/components/RoutePanel";
import { TripHeader } from "@/components/TripHeader";

export default function MapPage() {
  const { tripId } = useParams<{ tripId: string }>();
  const { data: workspace } = useTripWorkspace(tripId);

  if (workspace === undefined) return null;
  if (workspace === null) notFound();

  const { trip, places, schedules } = workspace;
  const confirmedPlaces = places.filter((place) => !place.isWishlist);

  return (
    <section className="page-shell">
      <TripHeader trip={trip} />
      <div className="map-layout">
        <LeafletMap places={confirmedPlaces} />
        <RoutePanel places={confirmedPlaces} schedules={schedules} />
      </div>
    </section>
  );
}
