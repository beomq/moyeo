import 'package:moyeo/data/models/trip_models.dart';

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

class ExpenseSplitResult {
  final Map<String, double> splits;
  final double remainder;

  ExpenseSplitResult({required this.splits, required this.remainder});
}

/// 해당 경비가 정산 연산에 포함되는지 여부
bool isExpenseSettleable(Expense expense) {
  return !expense.isDeposit &&
      expense.paymentType != 'common' &&
      expense.paymentType != 'private';
}

double calculateSettlementTotal(Iterable<Expense> expenses) {
  return expenses
      .where(isExpenseSettleable)
      .fold<double>(0.0, (sum, expense) => sum + expense.amountBase);
}

/// 현재 사용자가 부담한 경비 금액을 저장된 참여자 배분 기준으로 반환한다.
double calculatePersonalBurden({
  required Expense expense,
  required String userId,
}) {
  if (expense.isDeposit || expense.paymentType == 'common') return 0.0;

  if (expense.paymentType == 'private') {
    return expense.paidBy == userId ? expense.amountBase : 0.0;
  }

  if (expense.paymentType != 'personal' ||
      !expense.splitMembers.contains(userId)) {
    return 0.0;
  }

  return expense.splits[userId] ?? 0.0;
}

/// 경비의 유효 분담 대상 멤버 ID 집합 반환
List<String> resolveSplitTargetIds(Expense expense, List<TripMember> members) {
  if (expense.splitMembers.isNotEmpty) {
    return expense.splitMembers
        .where((id) => !expense.excludedMembers.contains(id))
        .toList();
  }
  return members
      .map((m) => m.id)
      .where((id) => !expense.excludedMembers.contains(id))
      .toList();
}

/// 경비의 멤버별 분담 금액을 계산한다.
/// [baseAmount]는 amount_base(원화 환산 기준)를 권장한다.
ExpenseSplitResult calculateExpenseSplits({
  required Expense expense,
  required List<TripMember> members,
}) {
  final targetIds = resolveSplitTargetIds(expense, members);

  // custom 모드이고 splits가 유효하면 그대로 사용
  if (expense.splitType == 'custom' && expense.splits.isNotEmpty) {
    final customSplits = {
      for (final id in targetIds)
        if (expense.splits.containsKey(id)) id: expense.splits[id]!,
    };
    final totalCustom = customSplits.values.fold<double>(
      0.0,
      (sum, v) => sum + v,
    );
    final remainder = expense.amountBase - totalCustom;
    return ExpenseSplitResult(splits: customSplits, remainder: remainder);
  }

  // unconfigured이거나 equal이면 균등 분배
  if (targetIds.isEmpty) {
    return ExpenseSplitResult(splits: {}, remainder: expense.amountBase);
  }

  final baseShare = expense.amountBase / targetIds.length;
  final splits = {for (final id in targetIds) id: baseShare};
  // 소수점 보정: 마지막 사람에게 나머지 금액 조정
  final total = splits.values.fold<double>(0.0, (sum, v) => sum + v);
  final remainder = expense.amountBase - total;
  if (remainder.abs() > 0.001 && splits.isNotEmpty) {
    final lastId = targetIds.last;
    splits[lastId] = (splits[lastId] ?? 0.0) + remainder;
  }
  return ExpenseSplitResult(splits: splits, remainder: 0.0);
}

/// 경비의 특정 멤버 정산 잔액(아직 안 받은/내야 할 금액)을 계산한다.
/// 결제자: 얼마나 더 받아야 하는지(양수)
/// 비결제자: 얼마나 별도로 복귀/송금해야 하는지(음수)
double calculateMemberSplitNet({
  required Expense expense,
  required String memberId,
  required List<TripMember> members,
}) {
  if (!isExpenseSettleable(expense)) return 0.0;

  final splitResult = calculateExpenseSplits(
    expense: expense,
    members: members,
  );
  final splits = splitResult.splits;
  if (splits.isEmpty) return 0.0;

  final paid = expense.paidBy == memberId ? expense.amountBase : 0.0;
  final owed = splits[memberId] ?? 0.0;
  return paid - owed;
}

/// 경비가 완전히 정산되었는지 확인
bool isExpenseFullySettled(Expense expense, List<TripMember> members) {
  if (!isExpenseSettleable(expense)) return true;

  final splitResult = calculateExpenseSplits(
    expense: expense,
    members: members,
  );
  final splits = splitResult.splits;
  if (splits.isEmpty) return false;

  for (final id in splits.keys) {
    if (id == expense.paidBy) continue; // 결제자는 수납 확인 대상이 아님
    final settled = expense.settledSplits[id] ?? false;
    if (!settled) return false;
  }
  return true;
}

/// 1. 멤버별 정산 밸런스 집계
List<MemberBalance> summarizeBalances(
  List<Expense> expenses,
  List<TripMember> members,
) {
  final settleableExpenses = expenses.where(isExpenseSettleable).toList();

  return members.map((member) {
    double paid = 0.0;
    double owedShare = 0.0;

    for (final expense in settleableExpenses) {
      final splitResult = calculateExpenseSplits(
        expense: expense,
        members: members,
      );
      final splits = splitResult.splits;
      if (splits.isEmpty) continue;

      if (expense.paidBy == member.id) {
        paid += expense.amountBase;
      }
      owedShare += splits[member.id] ?? 0.0;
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

/// 2. 최종 송금 경로 생성 (최소 이체 알고리즘)
List<SettlementTransfer> buildSettlementTransfers(
  List<MemberBalance> balances,
) {
  final debtors =
      balances
          .where((b) => b.net < -0.01)
          .map((b) => _TempBalance(userId: b.userId, amount: b.net.abs()))
          .toList();

  final creditors =
      balances
          .where((b) => b.net > 0.01)
          .map((b) => _TempBalance(userId: b.userId, amount: b.net))
          .toList();

  final transfers = <SettlementTransfer>[];
  int debtorIndex = 0;
  int creditorIndex = 0;

  while (debtorIndex < debtors.length && creditorIndex < creditors.length) {
    final debtor = debtors[debtorIndex];
    final creditor = creditors[creditorIndex];

    final amount =
        debtor.amount < creditor.amount ? debtor.amount : creditor.amount;
    if (amount > 0.01) {
      transfers.add(
        SettlementTransfer(
          fromUserId: debtor.userId,
          toUserId: creditor.userId,
          amount: amount,
        ),
      );
    }

    debtors[debtorIndex] = _TempBalance(
      userId: debtor.userId,
      amount: debtor.amount - amount,
    );
    creditors[creditorIndex] = _TempBalance(
      userId: creditor.userId,
      amount: creditor.amount - amount,
    );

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
