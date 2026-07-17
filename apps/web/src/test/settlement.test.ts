import { describe, expect, it } from "bun:test";
import { buildSettlementTransfers, splitEqualInBase, summarizeBalances } from "@/lib/settlement";
import type { Expense, TripMember } from "@/lib/types";
import { decodeExpenseMemo } from "@/lib/expensePrivacy";
import { viewerIdSchema } from "@/lib/workspaceIdentity";

const members: readonly TripMember[] = [
  { id: "owner", name: "Owner", role: "owner", status: "accepted", uploadCount: 0 },
  { id: "editor", name: "Editor", role: "editor", status: "accepted", uploadCount: 0 },
  { id: "viewer", name: "Viewer", role: "viewer", status: "accepted", uploadCount: 0 }
];

describe("settlement", () => {
  it("splits remainder to payer when equal split is not divisible", () => {
    // Given
    const userIds = members.map((member) => member.id);

    // When
    const participants = splitEqualInBase(10_001, userIds, "owner");

    // Then
    expect(participants).toEqual([
      { userId: "owner", amount: 3335, isSettled: false },
      { userId: "editor", amount: 3333, isSettled: false },
      { userId: "viewer", amount: 3333, isSettled: false }
    ]);
  });

  it("summarizes balances from participants as source of truth", () => {
    // Given
    const expense: Expense = {
      id: "meal",
      tripId: "trip",
      title: "Meal",
      totalAmount: 1000,
      currency: "JPY",
      fxRate: 10,
      amountBase: 10_000,
      paidBy: "owner",
      createdBy: viewerIdSchema.parse("00000000-0000-4000-8000-0000000000a1"),
      visibility: "trip",
      settlementScope: "included",
      splitType: "equal",
      expenseDate: "2026-06-03",
      participants: splitEqualInBase(10_000, members.map((member) => member.id), "owner"),
      memoMetadata: decodeExpenseMemo("")
    };

    // When
    const balances = summarizeBalances([expense], members);

    // Then
    expect(balances.find((balance) => balance.userId === "owner")?.net).toBe(6666);
    expect(balances.find((balance) => balance.userId === "editor")?.net).toBe(-3333);
    expect(balances.find((balance) => balance.userId === "viewer")?.net).toBe(-3333);
  });

  it("builds transfers from debtors to creditors", () => {
    // Given
    const balances = [
      { userId: "owner", name: "Owner", paid: 10_000, owedShare: 3_334, net: 6_666 },
      { userId: "editor", name: "Editor", paid: 0, owedShare: 3_333, net: -3_333 },
      { userId: "viewer", name: "Viewer", paid: 0, owedShare: 3_333, net: -3_333 }
    ];

    // When
    const transfers = buildSettlementTransfers(balances);

    // Then
    expect(transfers).toEqual([
      { fromUserId: "editor", toUserId: "owner", amount: 3333 },
      { fromUserId: "viewer", toUserId: "owner", amount: 3333 }
    ]);
  });

  it("excludes a canonical private mobile expense from every balance", () => {
    // Given
    const expense: Expense = {
      id: "private-mobile-expense",
      tripId: "trip",
      title: "개인 지출",
      totalAmount: 1000,
      currency: "KRW",
      fxRate: 1,
      amountBase: 1000,
      paidBy: "owner",
      createdBy: viewerIdSchema.parse("00000000-0000-4000-8000-0000000000a1"),
      visibility: "private",
      settlementScope: "excluded_canonical_private",
      splitType: "equal",
      expenseDate: "2026-06-03",
      participants: [{ userId: "editor", amount: 1000, isSettled: false }],
      memoMetadata: decodeExpenseMemo(""),
    };

    // When
    const balances = summarizeBalances([expense], members);

    // Then
    expect(balances.map((balance) => balance.net)).toEqual([0, 0, 0]);
  });
});
