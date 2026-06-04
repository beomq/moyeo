import { notFound } from "next/navigation";
import { getTripWorkspace } from "@/data/tripRepository";
import { ScheduleClient } from "./ScheduleClient";

type SchedulePageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function SchedulePage({ params }: SchedulePageProps) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId, { includePhotos: false });
  if (workspace === null) {
    notFound();
  }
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
