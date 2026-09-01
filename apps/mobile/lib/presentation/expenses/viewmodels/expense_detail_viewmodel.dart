import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_memo.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';

class ExpenseDetailKey {
  const ExpenseDetailKey({required this.tripId, required this.expenseId});

  final String tripId;
  final String expenseId;

  @override
  bool operator ==(Object other) {
    return other is ExpenseDetailKey &&
        other.tripId == tripId &&
        other.expenseId == expenseId;
  }

  @override
  int get hashCode => Object.hash(tripId, expenseId);
}

class ExpenseDetailState {
  const ExpenseDetailState({
    this.isSaving = false,
    this.isEditingSplit = false,
  });

  final bool isSaving;
  final bool isEditingSplit;

  ExpenseDetailState copyWith({bool? isSaving, bool? isEditingSplit}) {
    return ExpenseDetailState(
      isSaving: isSaving ?? this.isSaving,
      isEditingSplit: isEditingSplit ?? this.isEditingSplit,
    );
  }
}

class ExpenseDetailViewModel
    extends AutoDisposeFamilyNotifier<ExpenseDetailState, ExpenseDetailKey> {
  @override
  ExpenseDetailState build(ExpenseDetailKey arg) => const ExpenseDetailState();

  void setEditingSplit(bool isEditing) {
    state = state.copyWith(isEditingSplit: isEditing);
  }

  Future<Result<void, Exception>> toggleSettlement({
    required Expense expense,
    required List<TripMember> members,
    required String memberId,
    required bool settled,
  }) async {
    final updatedSettled = Map<String, bool>.from(expense.settledSplits)
      ..[memberId] = settled;
    final updatedExpense = expense.copyWith(settledSplits: updatedSettled);
    final status =
        isExpenseFullySettled(updatedExpense, members) ? 'settled' : 'unsplit';

    state = state.copyWith(isSaving: true);
    final result = await ref
        .read(expensesViewModelProvider(arg.tripId).notifier)
        .toggleSettlement(
          expenseId: expense.id,
          memberId: memberId,
          settled: settled,
          memo: buildSettlementMemo(
            expense: expense,
            settledSplits: updatedSettled,
          ),
          settlementStatus: status,
        );
    state = state.copyWith(isSaving: false);
    return result;
  }

  Future<Result<void, Exception>> deleteExpense() async {
    state = state.copyWith(isSaving: true);
    final result = await ref
        .read(expensesViewModelProvider(arg.tripId).notifier)
        .deleteExpense(arg.expenseId);
    state = state.copyWith(isSaving: false);
    return result;
  }
}

final expenseDetailViewModelProvider = NotifierProvider.autoDispose
    .family<ExpenseDetailViewModel, ExpenseDetailState, ExpenseDetailKey>(
      ExpenseDetailViewModel.new,
    );
