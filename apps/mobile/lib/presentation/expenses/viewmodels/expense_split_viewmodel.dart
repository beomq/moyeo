import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_memo.dart';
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
    this.mode = ExpenseSplitMode.equal,
    this.excludedMemberIds = const [],
    this.splits = const {},
    this.isInitialized = false,
    this.isSaving = false,
  });

  final ExpenseSplitMode mode;
  final List<String> excludedMemberIds;
  final Map<String, double> splits;
  final bool isInitialized;
  final bool isSaving;

  double remainderFor(Expense expense) =>
      expense.totalAmount -
      splits.values.fold(0.0, (sum, value) => sum + value);

  ExpenseSplitState copyWith({
    ExpenseSplitMode? mode,
    List<String>? excludedMemberIds,
    Map<String, double>? splits,
    bool? isInitialized,
    bool? isSaving,
  }) {
    return ExpenseSplitState(
      mode: mode ?? this.mode,
      excludedMemberIds: excludedMemberIds ?? this.excludedMemberIds,
      splits: splits ?? this.splits,
      isInitialized: isInitialized ?? this.isInitialized,
      isSaving: isSaving ?? this.isSaving,
    );
  }
}

class ExpenseSplitViewModel
    extends AutoDisposeFamilyNotifier<ExpenseSplitState, ExpenseSplitKey> {
  @override
  ExpenseSplitState build(ExpenseSplitKey arg) => const ExpenseSplitState();

  void initialize({
    required Expense expense,
    required List<TripMember> members,
  }) {
    if (state.isInitialized) return;
    final mode =
        expense.splitType == 'custom'
            ? ExpenseSplitMode.custom
            : ExpenseSplitMode.equal;
    final fx = expense.fxRate;
    final converted = {
      for (final entry in expense.splits.entries)
        entry.key: fx > 0 && fx != 1 ? entry.value / fx : entry.value,
    };
    final excluded = List<String>.unmodifiable(expense.excludedMembers);
    final initialSplits =
        mode == ExpenseSplitMode.equal && converted.isEmpty
            ? _equalSplits(expense, members, excluded)
            : converted;
    state = ExpenseSplitState(
      mode: mode,
      excludedMemberIds: excluded,
      splits: initialSplits,
      isInitialized: true,
    );
  }

  void selectMode({
    required ExpenseSplitMode mode,
    required Expense expense,
    required List<TripMember> members,
  }) {
    final splits =
        mode == ExpenseSplitMode.equal
            ? _equalSplits(expense, members, state.excludedMemberIds)
            : {
              for (final member in members)
                if (!state.excludedMemberIds.contains(member.id))
                  member.id: 0.0,
            };
    state = state.copyWith(mode: mode, splits: splits);
  }

  void toggleMember({
    required String memberId,
    required Expense expense,
    required List<TripMember> members,
  }) {
    final excluded = [...state.excludedMemberIds];
    if (excluded.contains(memberId)) {
      excluded.remove(memberId);
    } else {
      excluded.add(memberId);
    }
    final splits =
        state.mode == ExpenseSplitMode.equal
            ? _equalSplits(expense, members, excluded)
            : Map<String, double>.from(state.splits);
    state = state.copyWith(
      excludedMemberIds: List.unmodifiable(excluded),
      splits: splits,
    );
  }

  void updateCustomAmount(String memberId, String input) {
    final splits = Map<String, double>.from(state.splits)
      ..[memberId] = double.tryParse(input.replaceAll(',', '')) ?? 0.0;
    state = state.copyWith(splits: splits);
  }

  void pushRemainderToPayer(Expense expense) {
    final remainder = state.remainderFor(expense);
    if (remainder.abs() < 0.01) return;
    final splits = Map<String, double>.from(state.splits)
      ..[expense.paidBy] = (state.splits[expense.paidBy] ?? 0.0) + remainder;
    state = state.copyWith(splits: splits);
  }

  void distributeRemainder(Expense expense) {
    final remainder = state.remainderFor(expense);
    final targets = state.splits.keys
        .where((id) => !state.excludedMemberIds.contains(id))
        .toList(growable: false);
    if (remainder.abs() < 0.01 || targets.isEmpty) return;
    final splits = Map<String, double>.from(state.splits);
    final share = remainder / targets.length;
    for (final target in targets) {
      splits[target] = (splits[target] ?? 0.0) + share;
    }
    state = state.copyWith(splits: splits);
  }

  Future<Result<void, Exception>> save({
    required Expense expense,
    required List<TripMember> members,
  }) async {
    final targets = members
        .map((member) => member.id)
        .where((id) => !state.excludedMemberIds.contains(id));
    final expenseSplits = {
      for (final target in targets) target: state.splits[target] ?? 0.0,
    };
    if (!expenseSplits.containsKey(expense.paidBy) &&
        !state.excludedMemberIds.contains(expense.paidBy)) {
      expenseSplits[expense.paidBy] = 0.0;
    }
    final fx = expense.fxRate > 0 ? expense.fxRate : 1.0;
    final finalSplits = {
      for (final entry in expenseSplits.entries) entry.key: entry.value * fx,
    };

    state = state.copyWith(isSaving: true);
    final result = await ref
        .read(expensesViewModelProvider(arg.tripId).notifier)
        .saveExpenseSplits(
          expenseId: expense.id,
          splitMode: state.mode.name,
          memo: buildSplitMemo(
            expense: expense,
            splitType: state.mode.name,
            excludedMembers: state.excludedMemberIds,
            splits: finalSplits,
          ),
          finalSplits: finalSplits,
          excludedMembers: state.excludedMemberIds,
          settledSplits: expense.settledSplits,
        );
    state = state.copyWith(isSaving: false);
    return result;
  }

  Map<String, double> _equalSplits(
    Expense expense,
    List<TripMember> members,
    List<String> excludedMemberIds,
  ) {
    final targets = members
        .map((member) => member.id)
        .where((id) => !excludedMemberIds.contains(id))
        .toList(growable: false);
    if (targets.isEmpty) return const {};
    final factor =
        expense.currency == 'KRW' || expense.currency == 'JPY' ? 1.0 : 100.0;
    final share =
        ((expense.totalAmount / targets.length) * factor).floorToDouble() /
        factor;
    final splits = <String, double>{};
    var assigned = 0.0;
    for (var index = 0; index < targets.length - 1; index++) {
      splits[targets[index]] = share;
      assigned += share;
    }
    splits[targets.last] = expense.totalAmount - assigned;
    return splits;
  }
}

final expenseSplitViewModelProvider = NotifierProvider.autoDispose
    .family<ExpenseSplitViewModel, ExpenseSplitState, ExpenseSplitKey>(
      ExpenseSplitViewModel.new,
    );
