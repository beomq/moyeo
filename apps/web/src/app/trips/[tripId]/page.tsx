import { notFound } from "next/navigation";
import { getAuthenticatedViewerId, getTripWorkspace } from "@/data/tripRepository";
import { parseTripId } from "@/lib/workspaceIdentity";
import { TripDashboardClient } from "./TripDashboardClient";

export const dynamic = "force-dynamic";

type TripPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function TripPage({ params }: TripPageProps) {
  const { tripId } = await params;
  const viewerId = await getAuthenticatedViewerId();
  const typedTripId = parseTripId(tripId);
  if (viewerId === null || typedTripId === null) {
    notFound();
  }
  const workspace = await getTripWorkspace(viewerId, typedTripId);
  if (workspace === null) {
    notFound();
  }
  const { trip, schedules, places, expenses, members } = workspace;

  const totalBase = expenses.reduce((sum, exp) => sum + exp.amountBase, 0);

  // Dynamic day count from start date
  function getDayNumber(startDateStr: string): number {
    const today = new Date();
    const start = new Date(startDateStr);
    today.setHours(0, 0, 0, 0);
    start.setHours(0, 0, 0, 0);
    const diffTime = today.getTime() - start.getTime();
    const diffDays = Math.floor(diffTime / (1000 * 60 * 60 * 24)) + 1;
    return diffDays > 0 ? diffDays : 1;
  }

  const dayNumber = getDayNumber(trip.startDate);

  return (
    <TripDashboardClient
      trip={trip}
      schedules={schedules}
      places={places}
      expenses={expenses}
      totalBase={totalBase}
      dayNumber={dayNumber}
      members={members}
    />
  );
}
