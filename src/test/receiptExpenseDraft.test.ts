import { describe, expect, it } from "bun:test";
import { parseReceiptOcrText } from "@/lib/ocr";
import { buildReceiptExpenseDraft } from "@/lib/receiptExpenseDraft";

describe("receipt expense draft", () => {
  it("maps OCR candidates into a reviewable equal-expense draft", () => {
    // Given
    const candidates = parseReceiptOcrText("츠타 라멘\n2026年4月11日\n合計 ¥9,600");

    // When
    const draft = buildReceiptExpenseDraft({ candidates, fallbackDate: "2026-04-10", currency: "jpy", fxRate: 9.1 });

    // Then
    expect(draft).toEqual({
      title: "츠타 라멘",
      totalAmount: 9600,
      currency: "JPY",
      fxRate: 9.1,
      expenseDate: "2026-04-11",
      memo: "OCR 원문\n츠타 라멘\n2026年4月11日\n合計 ¥9,600"
    });
  });

  it("uses fallback values when OCR misses title, amount, or date", () => {
    // Given
    const candidates = parseReceiptOcrText("2026-04-11");

    // When
    const draft = buildReceiptExpenseDraft({ candidates, fallbackDate: "2026-04-10", currency: "krw", fxRate: 1 });

    // Then
    expect(draft.title).toBe("OCR 영수증 경비");
    expect(draft.totalAmount).toBeNull();
    expect(draft.expenseDate).toBe("2026-04-11");
  });
});
