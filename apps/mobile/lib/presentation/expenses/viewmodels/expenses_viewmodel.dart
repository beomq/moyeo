import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/providers/expense_mutation_provider.dart';
import '../../../data/providers/trip_provider.dart';
import '../../../data/repositories/expense_mutation_repository.dart';
import '../../../core/util/result.dart';
import '../../../data/models/global_currency_models.dart';
import '../../../data/models/global_currency_requests.dart';
import '../../../data/models/trip_models.dart';
import '../../../data/providers/auth_provider.dart';
import '../../../data/providers/currency_provider.dart';
import '../../../data/repositories/trip_repository.dart';
import 'expense_form_state.dart';
import 'expense_memo.dart';
import '../../profile/viewmodels/my_page_stats_viewmodel.dart';
import '../../workspace/viewmodels/trip_workspace_viewmodel.dart';
import '../../global_currency/viewmodels/global_currency_expense_plan.dart';
import 'package:uuid/uuid.dart';

enum ExpenseSave { confirmed, draft, savedButRefreshFailed }

/// Issued only after an actual private create returned an unknown outcome.
final class UnconfirmedPrivateCreate {
  UnconfirmedPrivateCreate._(this.viewer, this.command);
  final WorkspaceViewerIdentity viewer;
  final ExpenseCommand command;
}

class ExpensesViewModel
    extends FamilyNotifier<AsyncValue<List<Expense>>, String> {
  TripRepository get _tripRepository => ref.read(tripRepositoryProvider);
  final _pending = <WorkspaceViewerIdentity>{};
  bool _disposed = false;

  @override
  AsyncValue<List<Expense>> build(String arg) {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    final workspaceState = ref.watch(currentUserTripWorkspaceProvider(tripId));
    return workspaceState.when(
      initial: () => const AsyncValue.loading(),
      loading: () => const AsyncValue.loading(),
      error: (message) => AsyncValue.error(message, StackTrace.current),
      success: (workspace) => AsyncValue.data(workspace.expenses),
    );
  }

  String get tripId => arg;

  bool _current(WorkspaceViewerIdentity? writer) =>
      !_disposed &&
      writer != null &&
      ref.read(currentWorkspaceViewerProvider) == writer;

  Future<ExpenseSave> submit(
    ExpenseAccess access,
    ExpenseCommand command, {
    UnconfirmedPrivateCreate? retry,
    void Function(UnconfirmedPrivateCreate)? onUnknown,
    void Function()? onStored,
  }) async {
    final writer = access.viewer;
    if (!_current(writer) ||
        ref.read(currentUserProvider)?.id != writer.userId ||
        !identical(access, ref.read(expenseAccessProvider(tripId)))) {
      throw ExpenseWriteError.denied;
    }
    if (retry != null &&
        (retry.viewer != writer ||
            !retry.command.samePrivateCreateInput(command))) {
      throw ExpenseWriteError.denied;
    }
    final row = access.read.byExpenseId[command.params['p_expense_id']];
    final kept =
        row != null &&
        command.params['p_decision'] == 'reopen' &&
        ref.read(keptClosureProvider(row)).asData?.value == true;
    if (!access.allows(command, kept: kept) || !_pending.add(writer)) {
      throw ExpenseWriteError.denied;
    }
    // Authorize today's input above, but ask the server about the exact
    // original request. It checks prior results before testing both versions.
    final wire = retry?.command ?? command;
    try {
      try {
        await ref.read(expenseMutationRepositoryProvider).execute(wire);
      } on ExpenseWriteError catch (error) {
        if (error == ExpenseWriteError.unknown && wire.isPrivateCreate) {
          onUnknown?.call(UnconfirmedPrivateCreate._(writer, wire));
        }
        if (error == ExpenseWriteError.stale && _current(writer)) {
          await ref
              .read(currentUserTripWorkspaceProvider(tripId).notifier)
              .refreshSections(expenseSection);
        }
        rethrow;
      }
      if (!_current(writer)) throw ExpenseWriteError.denied;
      onStored?.call();
      if (command.affectsSpending) _invalidateSpending(writer);
      try {
        final result = await ref
            .read(currentUserTripWorkspaceProvider(tripId).notifier)
            .refreshSections(expenseSection, afterWrite: true);
        if (!_current(writer) ||
            result is Failure ||
            ref
                .read(workspaceReadStatusProvider(tripId))
                .savedButRefreshFailed) {
          return ExpenseSave.savedButRefreshFailed;
        }
      } on Exception {
        return ExpenseSave.savedButRefreshFailed;
      }
      return command.operation == ExpenseOperation.draft
          ? ExpenseSave.draft
          : ExpenseSave.confirmed;
    } finally {
      _pending.remove(writer);
    }
  }

  // Invalidate on the write result, not the workspace reload: that reload can
  // fail, and receipt-only reloads do not change the viewer's gross burden.
  void _invalidateSpending(WorkspaceViewerIdentity? writer) {
    if (_current(writer)) {
      ref.invalidate(myPageStatsProvider);
    }
  }

  // 1. 경비 등록
  Future<Result<void, Exception>> createExpense({
    required String? scheduleId,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String expenseDate,
    required ExpenseUsage usage,
    required ExpenseVisibility visibility,
  }) async {
    final currentUserId = ref.read(currentUserProvider)?.id;
    if (currentUserId == null) {
      return Result.failure(Exception('로그인 세션이 만료됐어요.'));
    }
    final writer = ref.read(currentWorkspaceViewerProvider);
    final result = await _tripRepository.createTripExpense(
      tripId: tripId,
      scheduleId: scheduleId,
      title: title,
      totalAmount: totalAmount,
      currency: currency,
      fxRate: fxRate,
      paidBy: currentUserId,
      expenseDate: expenseDate,
      memo: buildExpenseMemo(usage: usage),
      usageType: usage.databaseUsageTypeFor(visibility),
      visibility: visibility,
    );

    return result.when(
      success: (_) async {
        _invalidateSpending(writer);
        if (_current(writer)) await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  Future<Result<void, Exception>> createPublicExpenseV2({
    required GlobalCurrencyExpensePlan plan,
    required String? scheduleId,
    required String expenseDate,
    required ExpenseUsage usage,
    String? note,
  }) async {
    final currentUserId = ref.read(currentUserProvider)?.id;
    if (currentUserId == null) {
      return Result.failure(Exception('로그인 세션이 만료됐어요.'));
    }
    const uuid = Uuid();
    final writer = ref.read(currentWorkspaceViewerProvider);
    final repository = ref.read(currencyRepositoryProvider);
    final Result<String, Exception> result =
        plan.isDraft
            ? await repository.saveDraft(
              ExpenseCurrencyDraftCreate(
                tripId: tripId,
                scheduleId: scheduleId,
                title: plan.title,
                originalAmountMinor: plan.originalAmountMinor,
                originalCurrency: plan.originalCurrency,
                paidBy: plan.paidBy,
                expenseDate: expenseDate,
                memo: buildExpenseMemo(usage: usage, note: note),
                usageType: _globalUsageType(usage),
                participantIds: plan.participantIds,
                idempotencyKey: uuid.v4(),
              ),
            )
            : await repository.createExpenseV2(
              ExpenseV2Create(
                tripId: tripId,
                scheduleId: scheduleId,
                title: plan.title,
                originalAmountMinor: plan.originalAmountMinor,
                originalCurrency: plan.originalCurrency,
                baseAmountMinor: plan.baseAmountMinor!,
                fx: plan.fx!,
                paidBy: plan.paidBy,
                expenseDate: expenseDate,
                memo: buildExpenseMemo(usage: usage, note: note),
                usageType: _globalUsageType(usage),
                participantIds: plan.participantIds,
                participantAmountsMinor: plan.participantAmountsMinor,
                idempotencyKey: uuid.v4(),
              ),
            );
    return result.when(
      success: (id) async {
        if (!validExpenseId(id)) {
          return const Result<void, Exception>.failure(
            ExpenseWriteError.unknown,
          );
        }
        if (!plan.isDraft) _invalidateSpending(writer);
        if (_current(writer)) await _refreshAllCurrencyState();
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  Future<Result<void, Exception>> updatePublicExpenseV2({
    required String expenseId,
    required Expense currentExpense,
    required ExpenseCurrencyLedger ledger,
    required GlobalCurrencyExpensePlan plan,
  }) async {
    final currentUserId = ref.read(currentUserProvider)?.id;
    if (currentUserId == null || currentExpense.createdBy != currentUserId) {
      return Result.failure(Exception('경비를 찾을 수 없어요.'));
    }
    if (plan.isDraft) {
      return Result.failure(Exception('확정된 경비의 환율을 비울 수 없어요.'));
    }
    if (ledger.expenseId != expenseId) {
      return Result.failure(Exception('경비 기록을 확인할 수 없어요.'));
    }
    final writer = ref.read(currentWorkspaceViewerProvider);
    final result = await ref
        .read(currencyRepositoryProvider)
        .updateExpenseV2Amounts(
          ExpenseV2Update(
            expenseId: expenseId,
            originalAmountMinor: plan.originalAmountMinor,
            originalCurrency: plan.originalCurrency,
            baseAmountMinor: plan.baseAmountMinor!,
            fx: plan.fx!,
            participantIds: plan.participantIds,
            participantAmountsMinor: plan.participantAmountsMinor,
          ),
        );
    return result.when(
      success: (id) async {
        if (!validExpenseId(id) || id != expenseId) {
          return const Result<void, Exception>.failure(
            ExpenseWriteError.unknown,
          );
        }
        _invalidateSpending(writer);
        if (_current(writer)) await _refreshAllCurrencyState();
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  // 2. 경비 수정
  Future<Result<void, Exception>> updateExpense({
    required String expenseId,
    required Expense currentExpense,
    required String title,
    required double totalAmount,
    required String currency,
    required double fxRate,
    required String expenseDate,
    required ExpenseUsage usage,
    required ExpenseVisibility visibility,
  }) async {
    final currentUserId = ref.read(currentUserProvider)?.id;
    if (currentUserId == null || currentExpense.createdBy != currentUserId) {
      return Result.failure(Exception('경비를 찾을 수 없어요.'));
    }
    Future<Result<void, Exception>> update() {
      return _tripRepository.updateTripExpense(
        expenseId: expenseId,
        title: title,
        totalAmount: totalAmount,
        currency: currency,
        fxRate: fxRate,
        expenseDate: expenseDate,
        memo: buildExpenseMemo(usage: usage, existingExpense: currentExpense),
        usageType: usage.databaseUsageTypeFor(visibility),
      );
    }

    final writer = ref.read(currentWorkspaceViewerProvider);
    late Result<void, Exception> result;
    if (currentExpense.visibility == ExpenseVisibility.private &&
        visibility == ExpenseVisibility.trip) {
      final transition = await _tripRepository.setExpenseVisibility(
        expenseId: expenseId,
        visibility: visibility,
      );
      if (!_current(writer)) return Result.failure(ExpenseWriteError.denied);
      result = await transition.when(
        success: (_) => update(),
        failure: (error) async => Result.failure(error),
      );
    } else {
      result = await update();
      if (currentExpense.visibility != visibility) {
        if (!_current(writer)) return Result.failure(ExpenseWriteError.denied);
        result = await result.when(
          success:
              (_) => _tripRepository.setExpenseVisibility(
                expenseId: expenseId,
                visibility: visibility,
              ),
          failure: (error) async => Result.failure(error),
        );
      }
    }

    return result.when(
      success: (_) async {
        _invalidateSpending(writer);
        if (_current(writer)) await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  Future<Result<void, Exception>> createScheduleExpense({
    required String scheduleId,
    required ExpenseFormSubmission submission,
    required List<String> splitMemberIds,
    required String note,
  }) async {
    final currentUserId = ref.read(currentUserProvider)?.id;
    if (currentUserId == null) {
      return Result.failure(Exception('로그인 세션이 만료됐어요.'));
    }

    final writer = ref.read(currentWorkspaceViewerProvider);
    final usesAtomicPublicBatch =
        submission.usage == ExpenseUsage.shared &&
        submission.visibility == ExpenseVisibility.trip;
    final result =
        usesAtomicPublicBatch
            ? await _tripRepository.createExpense(
              tripId: tripId,
              scheduleId: scheduleId,
              title: submission.title,
              totalAmount: submission.totalAmount,
              currency: submission.currency,
              fxRate: submission.fxRate,
              amountBase: submission.totalAmount * submission.fxRate,
              paidBy: currentUserId,
              payerType: 'individual',
              splitMembers: splitMemberIds,
              note: note,
            )
            : await _tripRepository.createTripExpense(
              tripId: tripId,
              scheduleId: scheduleId,
              title: submission.title,
              totalAmount: submission.totalAmount,
              currency: submission.currency,
              fxRate: submission.fxRate,
              paidBy: currentUserId,
              expenseDate: submission.expenseDate,
              memo: buildExpenseMemo(usage: submission.usage, note: note),
              usageType: submission.usage.databaseUsageTypeFor(
                submission.visibility,
              ),
              visibility: submission.visibility,
            );

    return result.when(
      success: (_) async {
        _invalidateSpending(writer);
        if (_current(writer)) await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  // 3. 경비 삭제
  Future<Result<void, Exception>> deleteExpense(String expenseId) async {
    final writer = ref.read(currentWorkspaceViewerProvider);
    final result = await _tripRepository.deleteExpense(expenseId);

    return result.when(
      success: (_) async {
        _invalidateSpending(writer);
        if (_current(writer)) await _refreshWorkspace();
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
    final writer = ref.read(currentWorkspaceViewerProvider);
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
        _invalidateSpending(writer);
        if (_current(writer)) await _refreshWorkspace();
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
    final writer = ref.read(currentWorkspaceViewerProvider);
    final result = await _tripRepository.updateParticipantSettlement(
      expenseId: expenseId,
      memberId: memberId,
      settled: settled,
      memo: memo,
      settlementStatus: settlementStatus,
    );

    return result.when(
      success: (_) async {
        if (_current(writer)) await _refreshWorkspace();
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // Retired entry point. An expense ID list is not a versioned batch command.
  Future<Result<void, Exception>> settleAllExpenses({
    required List<String> expenseIds,
  }) async => Result.failure(ExpenseWriteError.denied);

  Future<void> _refreshWorkspace() async {
    await ref
        .read(currentUserTripWorkspaceProvider(tripId).notifier)
        .loadWorkspace(tripId, includePhotos: false);
  }

  Future<void> _refreshAllCurrencyState() async {
    ref.invalidate(tripCurrencyLedgersProvider(tripId));
    ref.invalidate(tripCurrencyDraftsProvider(tripId));
    ref.invalidate(tripCurrencySummaryProvider(tripId));
    await _refreshWorkspace();
  }
}

ExpenseUsageType _globalUsageType(ExpenseUsage usage) =>
    usage == ExpenseUsage.shared
        ? ExpenseUsageType.shared
        : ExpenseUsageType.individual;

final expensesViewModelProvider = NotifierProvider.family<
  ExpensesViewModel,
  AsyncValue<List<Expense>>,
  String
>(ExpensesViewModel.new);
