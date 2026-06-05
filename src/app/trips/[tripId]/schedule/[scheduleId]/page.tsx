"use client";

import { useParams, notFound } from "next/navigation";
import { useTripWorkspace } from "@/lib/useTripWorkspace";
import { ScheduleDetailClient } from "./ScheduleDetailClient";

export default function ScheduleDetailPage() {
  const { tripId, scheduleId } = useParams<{ tripId: string; scheduleId: string }>();
  const { data: workspace } = useTripWorkspace(tripId);

  if (workspace === undefined) return null;
  if (workspace === null) notFound();

  const { trip, places, schedules, expenses, members, photos, scheduleVotes } = workspace;

  const schedule = schedules.find((s) => s.id === scheduleId);
  if (!schedule) notFound();

  return (
    <ScheduleDetailClient
      trip={trip}
      schedule={schedule}
      places={places}
      expenses={expenses}
      members={members}
      allSchedules={schedules}
      photos={photos}
      scheduleVotes={scheduleVotes}
    />
  );
}
