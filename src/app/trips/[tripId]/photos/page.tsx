"use client";

import { useParams, notFound } from "next/navigation";
import { useTripWorkspace } from "@/lib/useTripWorkspace";
import { PhotosClient } from "./PhotosClient";

export default function PhotosPage() {
  const { tripId } = useParams<{ tripId: string }>();
  const { data: workspace } = useTripWorkspace(tripId);

  if (workspace === undefined) return null;
  if (workspace === null) notFound();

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
