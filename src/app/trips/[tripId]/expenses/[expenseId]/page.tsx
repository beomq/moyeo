import { notFound } from "next/navigation";
import { getTripWorkspace } from "@/data/tripRepository";
import { ExpenseDetailClient } from "./ExpenseDetailClient";

type ExpenseDetailPageProps = {
  readonly params: Promise<{
    readonly tripId: string;
    readonly expenseId: string;
  }>;
};

export default async function ExpenseDetailPage({ params }: ExpenseDetailPageProps) {
  const { tripId, expenseId } = await params;
  const workspace = await getTripWorkspace(tripId);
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
