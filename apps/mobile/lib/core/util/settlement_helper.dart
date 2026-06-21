import '../../data/models/trip_models.dart';

class MemberBalance {
  final String userId;
  final String name;
  final double paid;
  final double owedShare;
  final double net;

  MemberBalance({
    required this.userId,
    required this.name,
    required this.paid,
    required this.owedShare,
    required this.net,
  });
}

class SettlementTransfer {
  final String fromUserId;
  final String toUserId;
  final double amount;

  SettlementTransfer({
    required this.fromUserId,
    required this.toUserId,
    required this.amount,
  });
}

// 1. 멤버별 정산 밸런스 집계
List<MemberBalance> summarizeBalances(List<Expense> expenses, List<TripMember> members) {
  // 공금(shared) 결제, 회비 충전(isDeposit) 지출 제외
  final individualExpenses = expenses.where((e) => !e.isDeposit && e.payerType != 'shared').toList();

  return members.map((member) {
    // 해당 멤버가 지불한 총액
    final paid = individualExpenses
        .where((e) => e.paidBy == member.id)
        .fold<double>(0.0, (sum, e) => sum + e.amountBase);

    // 해당 멤버가 1/N로 부담해야 할 총액
    double owedShare = 0.0;
    for (final expense in individualExpenses) {
      if (expense.splitMembers.contains(member.id) && expense.splitMembers.isNotEmpty) {
        owedShare += expense.amountBase / expense.splitMembers.length;
      }
    }

    return MemberBalance(
      userId: member.id,
      name: member.name,
      paid: paid,
      owedShare: owedShare,
      net: paid - owedShare,
    );
  }).toList();
}

// 2. 최종 송금 경로 생성 (최소 이체 알고리즘)
List<SettlementTransfer> buildSettlementTransfers(List<MemberBalance> balances) {
  final debtors = balances
      .where((b) => b.net < -0.01)
      .map((b) => _TempBalance(userId: b.userId, amount: b.net.abs()))
      .toList();
      
  final creditors = balances
      .where((b) => b.net > 0.01)
      .map((b) => _TempBalance(userId: b.userId, amount: b.net))
      .toList();

  final transfers = <SettlementTransfer>[];
  int debtorIndex = 0;
  int creditorIndex = 0;

  while (debtorIndex < debtors.length && creditorIndex < creditors.length) {
    final debtor = debtors[debtorIndex];
    final creditor = creditors[creditorIndex];

    final amount = debtor.amount < creditor.amount ? debtor.amount : creditor.amount;
    if (amount > 0.01) {
      transfers.add(SettlementTransfer(
        fromUserId: debtor.userId,
        toUserId: creditor.userId,
        amount: amount,
      ));
    }

    debtors[debtorIndex] = _TempBalance(userId: debtor.userId, amount: debtor.amount - amount);
    creditors[creditorIndex] = _TempBalance(userId: creditor.userId, amount: creditor.amount - amount);

    if (debtors[debtorIndex].amount < 0.01) {
      debtorIndex++;
    }
    if (creditors[creditorIndex].amount < 0.01) {
      creditorIndex++;
    }
  }

  return transfers;
}

class _TempBalance {
  final String userId;
  final double amount;
  _TempBalance({required this.userId, required this.amount});
}
