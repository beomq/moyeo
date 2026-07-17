import {
  decodeExpenseMemo,
  deriveSettlementScope,
  expenseVisibilitySchema,
} from "@/lib/expensePrivacy";
import type { Expense } from "@/lib/types";
import { viewerIdSchema } from "@/lib/workspaceIdentity";
import type { ExpenseRow } from "@/lib/supabase/database";

export class ExpenseMapperError extends Error {
  constructor(readonly code: "invalid_creator" | "invalid_visibility") {
    super(
      code === "invalid_creator"
        ? "expense creator is required"
        : "invalid canonical expense visibility",
    );
    this.name = "ExpenseMapperError";
  }
}

function normalizeSettlementStatus(
  value: string | null,
): NonNullable<Expense["settlementStatus"]> {
  return value === "unsettled" || value === "settled" ? value : "unsplit";
}

function normalizeExpenseUsageType(
  value: string | null,
): NonNullable<Expense["usageType"]> {
  return value === "shared" ? "shared" : "individual";
}

export function mapExpenseRow(row: ExpenseRow): Expense {
  const visibility = expenseVisibilitySchema.safeParse(row.visibility);
  if (!visibility.success) {
    throw new ExpenseMapperError("invalid_visibility");
  }
  const createdBy = viewerIdSchema.safeParse(row.created_by);
  if (!createdBy.success) {
    throw new ExpenseMapperError("invalid_creator");
  }
  const memoMetadata = decodeExpenseMemo(row.memo ?? "");
  return {
    id: row.id,
    tripId: row.trip_id,
    ...(row.schedule_id === null ? {} : { scheduleId: row.schedule_id }),
    title: row.title,
    totalAmount: row.total_amount,
    currency: row.currency,
    fxRate: row.fx_rate,
    amountBase: row.amount_base,
    paidBy: row.paid_by,
    createdBy: createdBy.data,
    visibility: visibility.data,
    settlementScope: deriveSettlementScope({
      visibility: visibility.data,
      rawUsageType: row.usage_type,
      memo: memoMetadata,
    }),
    splitType: row.split_type,
    expenseDate: row.expense_date,
    participants: (row.expense_participants ?? []).map((participant) => ({
      userId: participant.user_id,
      amount: participant.amount,
      isSettled: participant.is_settled,
    })),
    memo: memoMetadata.note,
    memoMetadata,
    payerType: memoMetadata.payerType,
    payMethod: memoMetadata.payMethod,
    isDeposit: memoMetadata.isDeposit,
    settlementStatus: normalizeSettlementStatus(row.settlement_status),
    usageType: normalizeExpenseUsageType(row.usage_type),
  };
}
