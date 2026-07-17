import { notFound } from "next/navigation";
import { getAuthenticatedViewerId, getTripWorkspace } from "@/data/tripRepository";
import { parseTripId } from "@/lib/workspaceIdentity";
import { ExpenseDetailClient } from "./ExpenseDetailClient";

type ExpenseDetailPageProps = {
  readonly params: Promise<{
    readonly tripId: string;
    readonly expenseId: string;
  }>;
};

export default async function ExpenseDetailPage({ params }: ExpenseDetailPageProps) {
  const { tripId, expenseId } = await params;
  const viewerId = await getAuthenticatedViewerId();
  const typedTripId = parseTripId(tripId);
  if (viewerId === null || typedTripId === null) {
    notFound();
  }
  const workspace = await getTripWorkspace(viewerId, typedTripId);
  if (workspace === null) {
    notFound();
  }
  const { trip, expenses, members } = workspace;
  const expense = expenses.find((e) => e.id === expenseId);
  if (expense === undefined) {
    notFound();
  }

  return (
    <ExpenseDetailClient
      trip={trip}
      expense={expense}
      members={members}
    />
  );
}
