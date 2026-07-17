import { z } from "zod";
import type { Expense } from "@/lib/types";
import type { ViewerId } from "@/lib/workspaceIdentity";

export const expenseVisibilitySchema = z.enum(["trip", "private"]);
export const settlementScopeSchema = z.enum([
  "included",
  "excluded_canonical_private",
  "excluded_mobile_private",
  "excluded_mobile_common",
  "excluded_deposit",
  "excluded_web_individual",
]);

export type ExpenseVisibility = z.infer<typeof expenseVisibilitySchema>;
export type SettlementScope = z.infer<typeof settlementScopeSchema>;

const memoUsageTypeSchema = z.enum(["shared", "individual", "private"]);
const memoPayerTypeSchema = z.enum(["individual", "shared"]);
const memoPaymentTypeSchema = z.enum([
  "personal",
  "individual",
  "shared",
  "common",
  "private",
]);
const memoPayMethodSchema = z.enum(["cash", "card"]);
const structuredMemoSchema = z
  .object({
    note: z.string().optional(),
    memo: z.string().optional(),
    payerType: memoPayerTypeSchema.optional(),
    usageType: memoUsageTypeSchema.optional(),
    paymentType: memoPaymentTypeSchema.optional(),
    payMethod: memoPayMethodSchema.optional(),
    isDeposit: z.boolean().optional(),
    isRequest: z.boolean().optional(),
  })
  .passthrough();

export type ExpenseMemoMetadata =
  | {
      readonly kind: "structured";
      readonly serialized: string;
      readonly note: string;
      readonly fields: Readonly<Record<string, unknown>>;
      readonly payerType: "individual" | "shared";
      readonly usageType: "shared" | "individual" | "private" | null;
      readonly paymentType:
        | "personal"
        | "individual"
        | "shared"
        | "common"
        | "private"
        | null;
      readonly payMethod: "cash" | "card";
      readonly isDeposit: boolean;
      readonly isRequest: boolean;
    }
  | {
      readonly kind: "plain";
      readonly serialized: string;
      readonly note: string;
      readonly payerType: "individual";
      readonly usageType: null;
      readonly paymentType: null;
      readonly payMethod: "card";
      readonly isDeposit: false;
      readonly isRequest: false;
    };

function parseStructuredMemo(serialized: string): Readonly<Record<string, unknown>> | null {
  if (!serialized.startsWith("{") || !serialized.endsWith("}")) {
    return null;
  }
  try {
    const parsed = structuredMemoSchema.safeParse(JSON.parse(serialized));
    return parsed.success ? parsed.data : null;
  } catch (error) {
    if (error instanceof SyntaxError) {
      return null;
    }
    throw error;
  }
}

function optionalStringField(
  fields: Readonly<Record<string, unknown>>,
  name: "note" | "memo",
): string | null {
  const value = fields[name];
  return typeof value === "string" ? value : null;
}

export function decodeExpenseMemo(serialized: string): ExpenseMemoMetadata {
  const fields = parseStructuredMemo(serialized);
  if (fields === null) {
    return {
      kind: "plain",
      serialized,
      note: serialized,
      payerType: "individual",
      usageType: null,
      paymentType: null,
      payMethod: "card",
      isDeposit: false,
      isRequest: false,
    };
  }
  const parsed = structuredMemoSchema.parse(fields);
  return {
    kind: "structured",
    serialized,
    note: optionalStringField(fields, "note") ?? optionalStringField(fields, "memo") ?? "",
    fields,
    payerType: parsed.payerType ?? "individual",
    usageType: parsed.usageType ?? null,
    paymentType: parsed.paymentType ?? null,
    payMethod: parsed.payMethod ?? "card",
    isDeposit: parsed.isDeposit ?? false,
    isRequest: parsed.isRequest ?? false,
  };
}

export function mergeExpenseMemoNote(
  metadata: ExpenseMemoMetadata,
  note: string,
): string {
  switch (metadata.kind) {
    case "structured":
      return JSON.stringify({ ...metadata.fields, note });
    case "plain":
      return note;
    default: {
      const unreachable: never = metadata;
      throw new TypeError(`Unsupported expense memo metadata: ${String(unreachable)}`);
    }
  }
}

type SettlementScopeInput = {
  readonly visibility: ExpenseVisibility;
  readonly rawUsageType: string | null;
  readonly memo: ExpenseMemoMetadata;
};

export function deriveSettlementScope(input: SettlementScopeInput): SettlementScope {
  if (input.visibility === "private") {
    return "excluded_canonical_private";
  }
  if (input.memo.isDeposit || input.memo.isRequest) {
    return "excluded_deposit";
  }
  if (
    input.memo.payerType === "shared" ||
    input.memo.paymentType === "shared" ||
    input.memo.paymentType === "common"
  ) {
    return "excluded_mobile_common";
  }
  if (
    input.rawUsageType === "private" ||
    input.memo.usageType === "private" ||
    input.memo.paymentType === "private"
  ) {
    return "excluded_mobile_private";
  }
  if (input.rawUsageType === "individual") {
    return "excluded_web_individual";
  }
  return "included";
}

export function isSettlementIncluded(scope: SettlementScope): boolean {
  switch (scope) {
    case "included":
      return true;
    case "excluded_canonical_private":
    case "excluded_mobile_private":
    case "excluded_mobile_common":
    case "excluded_deposit":
    case "excluded_web_individual":
      return false;
    default: {
      const unreachable: never = scope;
      throw new TypeError(`Unsupported settlement scope: ${String(unreachable)}`);
    }
  }
}

export function visibleExpensesForViewer(
  expenses: readonly Expense[],
  viewerId: ViewerId,
): readonly Expense[] {
  return expenses.filter(
    (expense) => expense.visibility === "trip" || expense.createdBy === viewerId,
  );
}
