import { notFound } from "next/navigation";
import { LeafletMap } from "@/components/LeafletMap";
import { RoutePanel } from "@/components/RoutePanel";
import { TripHeader } from "@/components/TripHeader";
import { getTripWorkspace } from "@/data/tripRepository";

type MapPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function MapPage({ params }: MapPageProps) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId, { includePhotos: false });
  if (workspace === null) {
    notFound();
  }
  const { trip, places, schedules } = workspace;

  return (
    <section className="page-shell">
      <TripHeader trip={trip} />
      <div className="map-layout">
        <LeafletMap places={places} />
        <RoutePanel places={places} schedules={schedules} />
      </div>
    </section>
  );
}
