import { notFound } from "next/navigation";
import { getTripWorkspace } from "@/data/tripRepository";
import { ScheduleDetailClient } from "./ScheduleDetailClient";

type ScheduleDetailPageProps = {
  readonly params: Promise<{ readonly tripId: string; readonly scheduleId: string }>;
};

export default async function ScheduleDetailPage({ params }: ScheduleDetailPageProps) {
  const { tripId, scheduleId } = await params;
  const workspace = await getTripWorkspace(tripId);

  if (workspace === null) {
    notFound();
  }

  const { trip, places, schedules, expenses, members, photos } = workspace;

  const schedule = schedules.find((s) => s.id === scheduleId);
  if (!schedule) {
    notFound();
  }

  return (
    <ScheduleDetailClient
      trip={trip}
      schedule={schedule}
      places={places}
      expenses={expenses}
      members={members}
      allSchedules={schedules}
      photos={photos}
    />
  );
}
