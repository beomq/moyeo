import type { Expense, ExpenseParticipant, TripMember } from "./types";

export type MemberBalance = {
  readonly userId: string;
  readonly name: string;
  readonly paid: number;
  readonly owedShare: number;
  readonly net: number;
};

export type SettlementTransfer = {
  readonly fromUserId: string;
  readonly toUserId: string;
  readonly amount: number;
};

export function splitEqualInBase(amountBase: number, userIds: readonly string[], paidBy: string): readonly ExpenseParticipant[] {
  if (userIds.length === 0) {
    return [];
  }
  const baseShare = Math.floor(amountBase / userIds.length);
  const remainder = amountBase - baseShare * userIds.length;
  return userIds.map((userId) => ({
    userId,
    amount: baseShare + (userId === paidBy ? remainder : 0),
    isSettled: false
  }));
}

export function summarizeBalances(expenses: readonly Expense[], members: readonly TripMember[]): readonly MemberBalance[] {
  // 공금(shared) 결제 건, 회비 충전(deposit) 건, 그리고 개인 용도(individual usage) 지출은 N빵 정산에서 제외합니다.
  const individualExpenses = expenses.filter(
    (expense) => !expense.isDeposit && expense.payerType !== "shared" && expense.usageType !== "individual"
  );

  return members.map((member) => {
    const paid = individualExpenses
      .filter((expense) => expense.paidBy === member.id)
      .reduce((sum, expense) => sum + expense.amountBase, 0);
    const owedShare = individualExpenses
      .flatMap((expense) => expense.participants)
      .filter((participant) => participant.userId === member.id)
      .reduce((sum, participant) => sum + participant.amount, 0);
    return {
      userId: member.id,
      name: member.name,
      paid,
      owedShare,
      net: paid - owedShare
    };
  });
}

export function buildSettlementTransfers(balances: readonly MemberBalance[]): readonly SettlementTransfer[] {
  const debtors = balances
    .filter((balance) => balance.net < 0)
    .map((balance) => ({ userId: balance.userId, amount: Math.abs(balance.net) }));
  const creditors = balances
    .filter((balance) => balance.net > 0)
    .map((balance) => ({ userId: balance.userId, amount: balance.net }));
  const transfers: SettlementTransfer[] = [];
  let debtorIndex = 0;
  let creditorIndex = 0;

  while (debtorIndex < debtors.length && creditorIndex < creditors.length) {
    const debtor = debtors[debtorIndex];
    const creditor = creditors[creditorIndex];
    if (debtor === undefined || creditor === undefined) {
      break;
    }
    const amount = Math.min(debtor.amount, creditor.amount);
    if (amount > 0) {
      transfers.push({ fromUserId: debtor.userId, toUserId: creditor.userId, amount });
    }
    debtors[debtorIndex] = { ...debtor, amount: debtor.amount - amount };
    creditors[creditorIndex] = { ...creditor, amount: creditor.amount - amount };
    if (debtors[debtorIndex]?.amount === 0) {
      debtorIndex += 1;
    }
    if (creditors[creditorIndex]?.amount === 0) {
      creditorIndex += 1;
    }
  }

  return transfers;
}
