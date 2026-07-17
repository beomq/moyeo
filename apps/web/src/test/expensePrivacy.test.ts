import { describe, expect, it } from "bun:test";
import { mapExpenseRow } from "@/data/expenseMapper";
import { mergeExpenseMemoNote, visibleExpensesForViewer } from "@/lib/expensePrivacy";
import type { ExpenseRow } from "@/lib/supabase/database";
import { viewerIdSchema } from "@/lib/workspaceIdentity";

const creatorId = "00000000-0000-4000-8000-0000000000a1";
const payerId = "00000000-0000-4000-8000-0000000000b2";
const tripId = "00000000-0000-4000-8000-0000000000c3";

function expenseRow(overrides: Partial<ExpenseRow> = {}): ExpenseRow {
  return {
    id: "00000000-0000-4000-8000-0000000000d4",
    trip_id: tripId,
    place_id: null,
    schedule_id: null,
    title: "경비",
    total_amount: 1000,
    currency: "KRW",
    fx_rate: 1,
    amount_base: 1000,
    paid_by: payerId,
    split_type: "equal",
    expense_date: "2026-07-17",
    memo: JSON.stringify({ note: "메모", payerType: "individual", usageType: "shared", payMethod: "card", isDeposit: false }),
    settlement_status: "unsettled",
    usage_type: "shared",
    receipt_id: null,
    created_by: creatorId,
    visibility: "trip",
    created_at: "2026-07-17T00:00:00.000Z",
    updated_at: "2026-07-17T00:00:00.000Z",
    expense_participants: [],
    ...overrides,
  };
}

describe("canonical expense visibility mapper", () => {
  it("keeps a web individual expense trip-visible while excluding it from settlement", () => {
    // Given
    const row = expenseRow({ usage_type: "individual" });

    // When
    const expense = mapExpenseRow(row);

    // Then
    expect(expense.visibility).toBe("trip");
    expect(expense.settlementScope).toBe("excluded_web_individual");
  });

  it("excludes canonical mobile-private expenses from settlement", () => {
    // Given
    const row = expenseRow({
      paid_by: creatorId,
      usage_type: "private",
      visibility: "private",
      memo: JSON.stringify({ note: "비공개", payerType: "individual", usageType: "private", paymentType: "private", isDeposit: false }),
    });

    // When
    const expense = mapExpenseRow(row);

    // Then
    expect(expense.createdBy).toBe(viewerIdSchema.parse(creatorId));
    expect(expense.visibility).toBe("private");
    expect(expense.settlementScope).toBe("excluded_canonical_private");
    expect(mergeExpenseMemoNote(expense.memoMetadata, "수정된 메모")).toContain(
      '"paymentType":"private"',
    );
  });

  it("fails closed for malformed canonical visibility", () => {
    // Given
    const row = expenseRow({ visibility: "unknown" });

    // When / Then
    expect(() => mapExpenseRow(row)).toThrow("invalid canonical expense visibility");
  });

  it("does not infer private visibility from conflicting legacy mobile markers", () => {
    // Given
    const row = expenseRow({
      visibility: "trip",
      usage_type: "private",
      memo: JSON.stringify({ note: "충돌", paymentType: "private", usageType: "private" }),
    });

    // When
    const expense = mapExpenseRow(row);

    // Then
    expect(expense.visibility).toBe("trip");
    expect(expense.settlementScope).toBe("excluded_mobile_private");
  });

  it("removes an injected private row owned by another viewer", () => {
    // Given
    const privateExpense = mapExpenseRow(
      expenseRow({
        paid_by: creatorId,
        usage_type: "private",
        visibility: "private",
      }),
    );
    const publicExpense = mapExpenseRow(expenseRow({ id: "00000000-0000-4000-8000-0000000000e5" }));

    // When
    const visible = visibleExpensesForViewer(
      [privateExpense, publicExpense],
      viewerIdSchema.parse(payerId),
    );

    // Then
    expect(visible.map((expense) => expense.id)).toEqual([publicExpense.id]);
  });
});
