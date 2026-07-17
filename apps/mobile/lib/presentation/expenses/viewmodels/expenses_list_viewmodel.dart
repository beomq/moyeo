import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';

enum ExpensesListFilter { all, outstanding, settled }

class ExpensesListState {
  const ExpensesListState({
    this.filter = ExpensesListFilter.all,
    this.isSettling = false,
  });

  final ExpensesListFilter filter;
  final bool isSettling;

  ExpensesListState copyWith({
    ExpensesListFilter? filter,
    bool? isSettling,
  }) {
    return ExpensesListState(
      filter: filter ?? this.filter,
      isSettling: isSettling ?? this.isSettling,
    );
  }
}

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
      ExpensesListFilter.settled =>
        expenses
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

  Future<Result<void, Exception>> settleAll(List<Expense> expenses) async {
    final outstanding = outstandingExpenses(expenses);
    if (outstanding.isEmpty) return const Result.success(null);

    state = state.copyWith(isSettling: true);
    final result = await ref
        .read(expensesViewModelProvider(arg).notifier)
        .settleAllExpenses(expenseIds: outstanding.map((expense) => expense.id).toList());
    state = state.copyWith(isSettling: false);
    return result;
  }
}

final expensesListViewModelProvider = NotifierProvider.autoDispose.family<
  ExpensesListViewModel,
  ExpensesListState,
  String
>(ExpensesListViewModel.new);
