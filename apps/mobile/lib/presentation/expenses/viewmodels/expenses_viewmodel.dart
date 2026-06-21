import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/di/injection_container.dart';
import '../../../core/util/result.dart';
import '../../../data/models/trip_models.dart';
import '../../../data/repositories/trip_repository.dart';
import '../../workspace/viewmodels/trip_workspace_viewmodel.dart';

class ExpensesViewModel
    extends FamilyNotifier<AsyncValue<List<Expense>>, String> {
  late final TripRepository _tripRepository;

  @override
  AsyncValue<List<Expense>> build(String arg) {
    _tripRepository = sl<TripRepository>();

    final workspaceState = ref.watch(tripWorkspaceViewModelProvider(tripId));
    return workspaceState.when(
      initial: () => const AsyncValue.loading(),
      loading: () => const AsyncValue.loading(),
      error: (message) => AsyncValue.error(message, StackTrace.current),
      success: (workspace) => AsyncValue.data(workspace.expenses),
    );
  }

  String get tripId => arg;

  // 1. 경비 등록
  Future<Result<void, Exception>> createExpense({
    required String? scheduleId,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String paidBy,
    required String expenseDate,
    required String memo,
    required String usageType,
    required String? currentUserId,
  }) async {
    final result = await _tripRepository.createTripExpense(
      tripId: tripId,
      scheduleId: scheduleId,
      title: title,
      totalAmount: totalAmount,
      currency: currency,
      fxRate: fxRate,
      paidBy: paidBy,
      expenseDate: expenseDate,
      memo: memo,
      usageType: usageType,
      currentUserId: currentUserId,
    );

    return result.when(
      success: (_) async {
        await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 2. 경비 수정
  Future<Result<void, Exception>> updateExpense({
    required String expenseId,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String expenseDate,
    required String memo,
    required String usageType,
  }) async {
    final result = await _tripRepository.updateTripExpense(
      expenseId: expenseId,
      title: title,
      totalAmount: totalAmount,
      currency: currency,
      fxRate: fxRate,
      expenseDate: expenseDate,
      memo: memo,
      usageType: usageType,
    );

    return result.when(
      success: (_) async {
        await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 3. 경비 삭제
  Future<Result<void, Exception>> deleteExpense(String expenseId) async {
    final result = await _tripRepository.deleteExpense(expenseId);

    return result.when(
      success: (_) async {
        await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 4. 정산 설정 저장
  Future<Result<void, Exception>> saveExpenseSplits({
    required String expenseId,
    required String splitMode,
    required String memo,
    required Map<String, double> finalSplits,
    required List<String> excludedMembers,
    required Map<String, bool> settledSplits,
  }) async {
    final result = await _tripRepository.updateExpenseSplits(
      expenseId: expenseId,
      splitMode: splitMode,
      memo: memo,
      finalSplits: finalSplits,
      excludedMembers: excludedMembers,
      settledSplits: settledSplits,
    );

    return result.when(
      success: (_) async {
        await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 5. 수납 완료/취소 상태 토글
  Future<Result<void, Exception>> toggleSettlement({
    required String expenseId,
    required String memberId,
    required bool settled,
    required String memo,
    required String settlementStatus,
  }) async {
    final result = await _tripRepository.updateParticipantSettlement(
      expenseId: expenseId,
      memberId: memberId,
      settled: settled,
      memo: memo,
      settlementStatus: settlementStatus,
    );

    return result.when(
      success: (_) async {
        await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 6. 다수 경비 일괄 정산 완료 처리
  Future<Result<void, Exception>> settleAllExpenses({
    required List<String> expenseIds,
  }) async {
    final result = await _tripRepository.settleExpenses(expenseIds: expenseIds);

    return result.when(
      success: (_) async {
        await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  Future<void> _refreshWorkspace() async {
    await ref
        .read(tripWorkspaceViewModelProvider(tripId).notifier)
        .loadWorkspace(tripId, includePhotos: false);
  }
}

final expensesViewModelProvider = NotifierProvider.family<
    ExpensesViewModel,
    AsyncValue<List<Expense>>,
    String>(
  ExpensesViewModel.new,
);
