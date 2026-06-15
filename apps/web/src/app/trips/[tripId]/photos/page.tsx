"use client";

import { useParams, notFound } from "next/navigation";
import { useTripWorkspace } from "@/lib/useTripWorkspace";
import { useTripPhotos } from "@/lib/useTripPhotos";
import { PhotosClient } from "./PhotosClient";

export default function PhotosPage() {
  const { tripId } = useParams<{ tripId: string }>();
  const { data: workspace } = useTripWorkspace(tripId);
  const { data: photos = [] } = useTripPhotos(tripId);

  if (workspace === undefined) return null;
  if (workspace === null) notFound();

  const { trip, places, schedules, members } = workspace;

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
