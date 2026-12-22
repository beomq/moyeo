import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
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
  ExpenseCommand? _intent;
  @override
  ExpenseDetailState build(ExpenseDetailKey arg) {
    ref.watch(currentWorkspaceViewerProvider);
    _intent = null;
    return const ExpenseDetailState();
  }

  void setEditingSplit(bool isEditing) {
    state = state.copyWith(isEditingSplit: isEditing);
  }

  Future<ExpenseSave> toggleSettlement(
    ExpenseAccess access,
    String memberId,
    bool received,
  ) => _run(
    access,
    ExpenseCommand(ExpenseOperation.receipt, arg.tripId, {
      'p_expense_id': arg.expenseId,
      'p_user_id': memberId,
      'p_received': received,
      'p_expected_revision': access.read.snapshot.revision.toString(),
    }),
  );

  Future<ExpenseSave> deleteExpense(ExpenseAccess access) =>
      _run(access, access.change(arg.expenseId, 'delete', {}));

  Future<ExpenseSave> reviewClosure(
    ExpenseAccess access, {
    required bool reopen,
  }) => _run(
    access,
    access.review(arg.expenseId, reopen ? 'reopen' : 'keep_closed', {}),
  );

  Future<ExpenseSave> _run(ExpenseAccess access, ExpenseCommand next) async {
    if (state.isSaving || !access.read.current) throw ExpenseWriteError.denied;
    if (_intent?.sameIntent(next) != true) _intent = next;
    var active = true;
    ref.onDispose(() => active = false);
    state = state.copyWith(isSaving: true);
    try {
      return await ref
          .read(expensesViewModelProvider(arg.tripId).notifier)
          .submit(access, _intent!);
    } finally {
      if (active) {
        state = state.copyWith(isSaving: false, isEditingSplit: false);
      }
    }
  }
}

final expenseDetailViewModelProvider = NotifierProvider.autoDispose
    .family<ExpenseDetailViewModel, ExpenseDetailState, ExpenseDetailKey>(
      ExpenseDetailViewModel.new,
    );
