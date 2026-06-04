import { notFound } from "next/navigation";
import { getTripWorkspace } from "@/data/tripRepository";
import { parseReceiptOcrText } from "@/lib/ocr";
import { buildReceiptExpenseDraft } from "@/lib/receiptExpenseDraft";
import { ExpensesClient } from "./ExpensesClient";

type ExpensesPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function ExpensesPage({ params }: ExpensesPageProps) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId, { includePhotos: false });
  if (workspace === null) {
    notFound();
  }
  const { trip, expenses, members, schedules } = workspace;

  const ocrDraft = buildReceiptExpenseDraft({
    candidates: parseReceiptOcrText("츠타 라멘\n2026年4月11日\n小計 9,100\n合計 ¥9,600"),
    fallbackDate: trip.startDate,
    currency: "JPY",
    fxRate: 9.1
  });

  return (
    <ExpensesClient
      trip={trip}
      expenses={expenses}
      members={members}
      schedules={schedules}
      ocrDraft={{
        title: ocrDraft.title,
        totalAmount: ocrDraft.totalAmount,
        currency: ocrDraft.currency,
        fxRate: ocrDraft.fxRate,
        expenseDate: ocrDraft.expenseDate,
        memo: ocrDraft.memo ?? ""
      }}
    />
  );
}

