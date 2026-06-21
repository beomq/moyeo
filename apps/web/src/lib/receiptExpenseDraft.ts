import type { ReceiptOcrCandidates } from "./ocr";

export type ReceiptExpenseDraft = {
  readonly title: string;
  readonly totalAmount: number | null;
  readonly currency: string;
  readonly fxRate: number;
  readonly expenseDate: string;
  readonly memo: string;
};

export function buildReceiptExpenseDraft(input: {
  readonly candidates: ReceiptOcrCandidates;
  readonly fallbackDate: string;
  readonly currency: string;
  readonly fxRate: number;
}): ReceiptExpenseDraft {
  return {
    title: input.candidates.storeName ?? "OCR 영수증 경비",
    totalAmount: input.candidates.totalAmount,
    currency: input.currency.toUpperCase(),
    fxRate: input.fxRate,
    expenseDate: input.candidates.date ?? input.fallbackDate,
    memo: `OCR 원문\n${input.candidates.text}`
  };
}
