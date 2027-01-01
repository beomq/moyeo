import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/data/models/trip_models.dart';

enum ExpensesListFilter { all, outstanding, settled }

class ExpensesListState {
  const ExpensesListState({
    this.filter = ExpensesListFilter.all,
  });

  final ExpensesListFilter filter;

  ExpensesListState copyWith({ExpensesListFilter? filter}) {
    return ExpensesListState(
      filter: filter ?? this.filter,
    );
  }
}

/// Partition the page once per immutable publication; counts and chips use
/// these same lists. A review or a non-participating row is not a receipt.
class ExpensePageGroups {
  ExpensePageGroups(SettlementRead read) {
    SettlementBatch? active;
    final closed = <String>{};
    try {
      active = read.snapshot.batch;
      closed.addAll(read.snapshot.batchHistory.where((b) => b.state == 'closed').map((b) => b.id));
    } on FormatException {
      // Still show the rows, but do not certify an unreadable batch as closed.
    }
    for (final row in read.rows) {
      all.add(row.expense);
      if (!row.isShared || read.questions(row).isNotEmpty) continue;
      if (row.batchId == null && row.reasons.isNotEmpty) {
        // 떠난 사람이 있어도 정산할 수 있는 경비.
        if (read.snapshot.start?.notCounted.contains(row.expense.id) != true) {
          outstanding.add(row.expense);
        }
        continue;
      }
      switch (row.settlementKind) {
        case SettlementKind.open:
          outstanding.add(row.expense);
        case SettlementKind.batch:
          if (row.legacyClosed || closed.contains(row.batchId)) {
            settled.add(row.expense);
          } else if (active != null && active.id == row.batchId &&
              (active.live || read.projection?.status == SettlementProjectionStatus.activeBatch)) {
            // The checked source rows retain their parent status until the
            // final reversal unlocks them, even while the batch is active.
            (active.closedAt != null ? settled : outstanding).add(row.expense);
          }
        case SettlementKind.direct:
          settled.add(row.expense);
        case SettlementKind.review || SettlementKind.notRequired:
          break;
      }
    }
  }
  final all = <Expense>[], outstanding = <Expense>[], settled = <Expense>[];
  List<Expense> visible(ExpensesListFilter filter) => switch (filter) {
    ExpensesListFilter.all => all,
    ExpensesListFilter.outstanding => outstanding,
    ExpensesListFilter.settled => settled,
  };
}

final _pages = Expando<ExpensePageGroups>();
ExpensePageGroups groupsFor(SettlementRead read) =>
    _pages[read] ??= ExpensePageGroups(read);

class ExpensesListViewModel
    extends AutoDisposeFamilyNotifier<ExpensesListState, String> {
  @override
  ExpensesListState build(String arg) => const ExpensesListState();

  void selectFilter(ExpensesListFilter filter) {
    state = state.copyWith(filter: filter);
  }

  List<Expense> visibleExpenses(List<Expense> expenses) {
    return switch (state.filter) {
      ExpensesListFilter.all => expenses,
      ExpensesListFilter.outstanding => outstandingExpenses(expenses),
      ExpensesListFilter.settled => expenses
          .where(
            (expense) =>
                isExpenseSettleable(expense) &&
                expense.settlementStatus == 'settled',
          )
          .toList(growable: false),
    };
  }

  List<Expense> outstandingExpenses(List<Expense> expenses) {
    return expenses
        .where(
          (expense) =>
              isExpenseSettleable(expense) &&
              (expense.settlementStatus ?? 'unsplit') != 'settled',
        )
        .toList(growable: false);
  }

}

final expensesListViewModelProvider = NotifierProvider.autoDispose
    .family<ExpensesListViewModel, ExpensesListState, String>(
      ExpensesListViewModel.new,
    );
