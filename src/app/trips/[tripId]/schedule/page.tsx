"use client";

import { useParams, notFound } from "next/navigation";
import { useTripWorkspace } from "@/lib/useTripWorkspace";
import { ScheduleClient } from "./ScheduleClient";

export default function SchedulePage() {
  const { tripId } = useParams<{ tripId: string }>();
  const { data: workspace } = useTripWorkspace(tripId);

  if (workspace === undefined) return null;
  if (workspace === null) notFound();

  const { trip, places, schedules, expenses, members } = workspace;

  return (
    <ScheduleClient
      trip={trip}
      places={places}
      schedules={schedules}
      expenses={expenses}
      members={members}
    />
  );
}
