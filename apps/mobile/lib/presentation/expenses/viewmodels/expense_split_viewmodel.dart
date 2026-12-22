import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';

enum ExpenseSplitMode { equal, custom }

class ExpenseSplitKey {
  const ExpenseSplitKey({required this.tripId, required this.expenseId});

  final String tripId;
  final String expenseId;

  @override
  bool operator ==(Object other) {
    return other is ExpenseSplitKey &&
        other.tripId == tripId &&
        other.expenseId == expenseId;
  }

  @override
  int get hashCode => Object.hash(tripId, expenseId);
}

class ExpenseSplitState {
  const ExpenseSplitState({
    this.mode = ExpenseSplitMode.custom,
    this.excludedMemberIds = const [],
    this.splits = const {},
    this.totalMinor,
    this.exponent = 0,
    this.isSaving = false,
  });
  final ExpenseSplitMode mode;
  final List<String> excludedMemberIds;
  final Map<String, String> splits;
  final BigInt? totalMinor;
  final int exponent;
  final bool isSaving;
  bool get isInitialized => totalMinor != null;
  String format(BigInt value) => MoneyMinor.format(value, exponent: exponent);

  Map<String, BigInt>? get included {
    final result = <String, BigInt>{};
    for (final entry in splits.entries) {
      if (excludedMemberIds.contains(entry.key)) continue;
      try {
        final amount = MoneyMinor.parse(entry.value.trim(), exponent: exponent);
        if (amount.isNegative) return null;
        result[entry.key] = amount;
      } on FormatException {
        return null;
      }
    }
    return result.isEmpty ? null : result;
  }

  BigInt? get remainder {
    final values = included;
    return values == null
        ? null
        : totalMinor! - values.values.fold(BigInt.zero, (a, b) => a + b);
  }

  bool get valid => remainder == BigInt.zero;
  ExpenseSplitState copyWith({
    ExpenseSplitMode? mode,
    List<String>? excludedMemberIds,
    Map<String, String>? splits,
    bool? isSaving,
  }) => ExpenseSplitState(
    mode: mode ?? this.mode,
    excludedMemberIds: excludedMemberIds ?? this.excludedMemberIds,
    splits: splits ?? this.splits,
    isSaving: isSaving ?? this.isSaving,
    totalMinor: totalMinor,
    exponent: exponent,
  );
}

class ExpenseSplitViewModel
    extends AutoDisposeFamilyNotifier<ExpenseSplitState, ExpenseSplitKey> {
  ExpenseCommand? _intent;
  @override
  ExpenseSplitState build(ExpenseSplitKey arg) => const ExpenseSplitState();

  void initialize({
    required List<TripMember> members,
    required BigInt totalMinor,
    required int exponent,
    required Map<String, BigInt> shares,
  }) {
    if (state.isInitialized) return;
    state = ExpenseSplitState(
      totalMinor: totalMinor,
      exponent: exponent,
      excludedMemberIds: [
        for (final m in members)
          if (!shares.containsKey(m.id)) m.id,
      ],
      splits: {
        for (final m in members)
          m.id: MoneyMinor.format(
            shares[m.id] ?? BigInt.zero,
            exponent: exponent,
          ),
      },
    );
  }

  Map<String, String> _equal(List<String> excluded) {
    final ids = state.splits.keys.where((id) => !excluded.contains(id));
    final amounts =
        ids.isEmpty
            ? <String, BigInt>{}
            : MoneyMinor.equalSplit(state.totalMinor!, ids);
    return {
      for (final id in state.splits.keys)
        id: state.format(amounts[id] ?? BigInt.zero),
    };
  }

  void selectMode({required ExpenseSplitMode mode}) {
    if (state.isSaving) return;
    state = state.copyWith(
      mode: mode,
      splits:
          mode == ExpenseSplitMode.equal
              ? _equal(state.excludedMemberIds)
              : state.splits,
    );
  }

  void toggleMember({
    required String memberId,
    required Expense expense,
    required List<TripMember> members,
  }) {
    if (state.isSaving || !state.splits.containsKey(memberId)) return;
    final excluded = [...state.excludedMemberIds];
    if (!excluded.remove(memberId)) excluded.add(memberId);
    state = state.copyWith(
      excludedMemberIds: excluded,
      splits:
          state.mode == ExpenseSplitMode.equal
              ? _equal(excluded)
              : state.splits,
    );
  }

  void updateCustomAmount(String memberId, String input) {
    if (state.isSaving ||
        state.mode != ExpenseSplitMode.custom ||
        !state.splits.containsKey(memberId) ||
        state.excludedMemberIds.contains(memberId)) {
      return;
    }
    state = state.copyWith(splits: {...state.splits, memberId: input});
  }

  void pushRemainderToPayer(Expense expense) {
    final current = state.included?[expense.paidBy];
    if (state.isSaving || current == null) return;
    final next = current + state.remainder!;
    if (!next.isNegative) {
      updateCustomAmount(expense.paidBy, state.format(next));
    }
  }

  void distributeRemainder(Expense expense) {
    final targets = state.included;
    if (state.isSaving || targets == null) return;
    final delta = state.remainder!;
    final parts = MoneyMinor.equalSplit(delta.abs(), targets.keys);
    final splits = {...state.splits};
    for (final id in targets.keys) {
      final value =
          targets[id]! + (delta.isNegative ? -parts[id]! : parts[id]!);
      if (value.isNegative) return;
      splits[id] = state.format(value);
    }
    state = state.copyWith(splits: splits);
  }

  Future<ExpenseSave> save(Expense expense, ExpenseAccess access) async {
    final row = access.read.byExpenseId[arg.expenseId];
    final shares = state.included;
    if (state.isSaving ||
        row == null ||
        !identical(row.expense, expense) ||
        !row.isShared ||
        !access.canEdit(row) ||
        row.reasons.isNotEmpty ||
        row.ledger == null ||
        row.ledger!.baseAmountMinor != state.totalMinor ||
        state.exponent != access.read.snapshot.exponent ||
        shares == null ||
        !shares.keys.every(access.members.containsKey) ||
        !state.valid) {
      throw ExpenseWriteError.denied;
    }
    if (shares.length == row.shares.length &&
        row.shares.every((s) => shares[s.userId] == s.amountMinor)) {
      throw const FormatException('분담 변경 사항이 없습니다.');
    }
    final next = access.change(expense.id, 'split', {
      'shares': shares.map((key, value) => MapEntry(key, value.toString())),
    });
    if (_intent?.sameIntent(next) != true) _intent = next;
    state = state.copyWith(isSaving: true);
    var active = true;
    ref.onDispose(() => active = false);
    try {
      return await ref
          .read(expensesViewModelProvider(arg.tripId).notifier)
          .submit(access, _intent!);
    } finally {
      if (active) state = state.copyWith(isSaving: false);
    }
  }
}

final expenseSplitViewModelProvider = NotifierProvider.autoDispose
    .family<ExpenseSplitViewModel, ExpenseSplitState, ExpenseSplitKey>(
      ExpenseSplitViewModel.new,
    );
