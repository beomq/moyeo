"use client";

import { useParams, notFound } from "next/navigation";
import { useTripWorkspace } from "@/lib/useTripWorkspace";
import { parseReceiptOcrText } from "@/lib/ocr";
import { buildReceiptExpenseDraft } from "@/lib/receiptExpenseDraft";
import { ExpensesClient } from "./ExpensesClient";

export default function ExpensesPage() {
  const { tripId } = useParams<{ tripId: string }>();
  const { data: workspace } = useTripWorkspace(tripId);

  if (workspace === undefined) return null;
  if (workspace === null) notFound();

  const { trip, expenses, members, schedules } = workspace;

  const ocrDraft = buildReceiptExpenseDraft({
    candidates: parseReceiptOcrText("츠타 라멘\n2026年4月11日\n小計 9,100\n合計 ¥9,600"),
    fallbackDate: trip.startDate,
    currency: "JPY",
    fxRate: 9.1,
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
        memo: ocrDraft.memo ?? "",
      }}
    />
  );
}
