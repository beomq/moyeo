import { describe, expect, it } from "bun:test";
import { parseReceiptOcrText } from "@/lib/ocr";

describe("receipt OCR parsing", () => {
  it("extracts Korean receipt store, date, and total amount", () => {
    // Given
    const text = "우에노 라멘\n2026-04-11\n품목 4,800\n합계 ₩87,360";

    // When
    const result = parseReceiptOcrText(text);

    // Then
    expect(result.storeName).toBe("우에노 라멘");
    expect(result.date).toBe("2026-04-11");
    expect(result.totalAmount).toBe(87360);
  });

  it("extracts Japanese date and total line", () => {
    // Given
    const text = "TSUTA\n2026年4月11日\n小計 9,100\n合計 ¥9,600";

    // When
    const result = parseReceiptOcrText(text);

    // Then
    expect(result.storeName).toBe("TSUTA");
    expect(result.date).toBe("2026-04-11");
    expect(result.totalAmount).toBe(9600);
  });
});
