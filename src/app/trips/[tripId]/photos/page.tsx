import { notFound } from "next/navigation";
import { getTripWorkspace } from "@/data/tripRepository";
import { PhotosClient } from "./PhotosClient";

type PhotosPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function PhotosPage({ params }: PhotosPageProps) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId);
  if (workspace === null) {
    notFound();
  }
  const { trip, photos, places, schedules, members } = workspace;

  return (
    <PhotosClient
      trip={trip}
      photos={photos}
      places={places}
      schedules={schedules}
      members={members}
    />
  );
}
