import { notFound } from "next/navigation";
import { getTripWorkspace } from "@/data/tripRepository";
import { PlacesClient } from "./PlacesClient";

type PlacesPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function PlacesPage({ params }: PlacesPageProps) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId);
  if (workspace === null) {
    notFound();
  }
  const { trip, places, expenses, photos, schedules } = workspace;

  return (
    <PlacesClient
      trip={trip}
      places={places}
      expenses={expenses}
      photos={photos}
      schedules={schedules}
    />
  );
}
