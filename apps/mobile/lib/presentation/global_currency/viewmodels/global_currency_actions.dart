import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_currency_requests.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

class GlobalCurrencyActionState {
  const GlobalCurrencyActionState({
    this.isSaving = false,
    this.baseChangeReviewId,
    this.selectedBaseCurrency,
    this.baseRateTexts = const {},
    this.draftToFinalize,
    this.finalizeRateText = '',
    this.message,
  });

  final bool isSaving;
  final String? baseChangeReviewId;
  final String? selectedBaseCurrency;
  final Map<String, String> baseRateTexts;
  final ExpenseCurrencyDraft? draftToFinalize;
  final String finalizeRateText;
  final String? message;

  GlobalCurrencyActionState copyWith({
    bool? isSaving,
    Object? baseChangeReviewId = _unset,
    Object? selectedBaseCurrency = _unset,
    Map<String, String>? baseRateTexts,
    Object? draftToFinalize = _unset,
    String? finalizeRateText,
    Object? message = _unset,
  }) => GlobalCurrencyActionState(
    isSaving: isSaving ?? this.isSaving,
    baseChangeReviewId:
        identical(baseChangeReviewId, _unset)
            ? this.baseChangeReviewId
            : baseChangeReviewId as String?,
    selectedBaseCurrency:
        identical(selectedBaseCurrency, _unset)
            ? this.selectedBaseCurrency
            : selectedBaseCurrency as String?,
    baseRateTexts: baseRateTexts ?? this.baseRateTexts,
    draftToFinalize:
        identical(draftToFinalize, _unset)
            ? this.draftToFinalize
            : draftToFinalize as ExpenseCurrencyDraft?,
    finalizeRateText: finalizeRateText ?? this.finalizeRateText,
    message: identical(message, _unset) ? this.message : message as String?,
  );
}

const _unset = Object();

class GlobalCurrencyActions
    extends AutoDisposeFamilyNotifier<GlobalCurrencyActionState, String> {
  var _baseInputRevision = 0;
  var _disposed = false;

  @override
  GlobalCurrencyActionState build(String arg) {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    ref.watch(currentWorkspaceViewerProvider);
    return const GlobalCurrencyActionState();
  }

  void beginFinalizeDraft(ExpenseCurrencyDraft draft, String baseCurrency) {
    if (_disposed || state.isSaving) return;
    // The panel reads the notifier before pushing the route. Bridge that
    // gap only until the dialog starts watching (or the host unsubscribes).
    final selection = ref.keepAlive();
    ref.onAddListener(selection.close);
    ref.onCancel(selection.close);
    state = state.copyWith(
      draftToFinalize: draft,
      finalizeRateText: draft.originalCurrency == baseCurrency ? '1' : '',
      message: null,
    );
  }

  void setFinalizeRate(String value) {
    if (_disposed || state.isSaving || state.draftToFinalize == null) return;
    state = state.copyWith(finalizeRateText: value, message: null);
  }

  void beginBaseChange({
    required String currentBaseCurrency,
    required Iterable<String> currencies,
  }) {
    _baseInputRevision += 1;
    state = state.copyWith(
      baseChangeReviewId: null,
      selectedBaseCurrency: currentBaseCurrency,
      baseRateTexts: {
        for (final currency in currencies)
          currency: currency == currentBaseCurrency ? '1' : '',
      },
      message: null,
    );
  }

  void selectBaseCurrency(String currency) {
    _baseInputRevision += 1;
    state = state.copyWith(
      selectedBaseCurrency: currency,
      baseChangeReviewId: null,
      baseRateTexts: {
        for (final source in state.baseRateTexts.keys)
          source: source == currency ? '1' : '',
      },
      message: null,
    );
  }

  void setBaseRate(String currency, String value) {
    _baseInputRevision += 1;
    state = state.copyWith(
      baseChangeReviewId: null,
      baseRateTexts: {...state.baseRateTexts, currency: value},
      message: null,
    );
  }

  Future<Result<String, Exception>> finalizeDraft({
    required List<CurrencyCatalogEntry> catalog,
    required String baseCurrency,
  }) async {
    if (_disposed) return _accountChanged();
    if (state.isSaving) return Result.failure(Exception('이미 확정 중이에요.'));
    final draft = state.draftToFinalize;
    if (draft == null) {
      return Result.failure(Exception('환율을 정할 경비를 다시 선택해 주세요.'));
    }
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null ||
        viewer.userId != draft.createdBy ||
        draft.tripId != arg) {
      return _accountChanged();
    }
    // A dialog may outlive the subscription that supplied its draft.
    final status = ref.read(workspaceReadStatusProvider(arg));
    if (ref.read(expenseBackendProvider) ||
        status.loaded.isNotEmpty ||
        status.failed.isNotEmpty) {
      final read = ref.read(settlementProvider(arg)).asData?.value;
      final member = ref
          .read(currentUserTripWorkspaceProvider(arg))
          .whenOrNull(
            success:
                (w) =>
                    w.members.where((m) => m.id == viewer.userId).firstOrNull,
          );
      final current = read?.drafts.where((d) => d.id == draft.id).firstOrNull;
      if (read == null ||
          !read.current ||
          !status.canWrite(WorkspaceSection.members) ||
          member?.status != 'accepted' ||
          !const {'owner', 'editor'}.contains(member?.role) ||
          current == null ||
          current.createdBy != viewer.userId ||
          current.updatedAt != draft.updatedAt ||
          current.idempotencyKey != draft.idempotencyKey ||
          current.originalAmountMinor != draft.originalAmountMinor ||
          current.originalCurrency != draft.originalCurrency ||
          read.snapshot.baseCurrency != baseCurrency ||
          ![baseCurrency, draft.originalCurrency].every(
            (code) => catalog.any(
              (c) =>
                  c.active &&
                  c.code == code &&
                  c.exponent == read.catalog[code]?.exponent,
            ),
          )) {
        return Result.failure(ExpenseWriteError.stale);
      }
    }
    if (draft.participantIds.isEmpty ||
        draft.participantIds.toSet().length != draft.participantIds.length ||
        (draft.originalCurrency != baseCurrency &&
            !RegExp(
              r'^\d{1,18}(\.\d{1,12})?$',
            ).hasMatch(state.finalizeRateText.trim()))) {
      return Result.failure(Exception('수혜자와 환율을 확인해 주세요.'));
    }
    final lease = ref.keepAlive();
    state = state.copyWith(isSaving: true, message: null);
    try {
      final originalExponent = _exponent(catalog, draft.originalCurrency);
      final baseExponent = _exponent(catalog, baseCurrency);
      final fx =
          draft.originalCurrency == baseCurrency
              ? FxSnapshot.sameCurrency()
              : FxSnapshot.manualActual(rate: state.finalizeRateText.trim());
      final baseMinor = MoneyMinor.convert(
        originalMinor: draft.originalAmountMinor,
        originalExponent: originalExponent,
        baseExponent: baseExponent,
        rate: DecimalRate.parse(fx.rate),
      );
      final split = MoneyMinor.equalSplit(baseMinor, draft.participantIds);
      if (!_viewerMatches(viewer)) return _accountChanged();
      final result = await ref
          .read(currencyRepositoryProvider)
          .finalizeDraft(
            ExpenseCurrencyDraftFinalize(
              draftId: draft.id,
              baseAmountMinor: baseMinor,
              fx: fx,
              participantAmountsMinor: [
                for (final id in draft.participantIds) split[id]!,
              ],
            ),
          );
      if (!_viewerMatches(viewer)) return _accountChanged();
      return await result.when(
        success: (value) async {
          if (!validExpenseId(value) || value == draft.id) {
            return Result<String, Exception>.failure(ExpenseWriteError.unknown);
          }
          ref.invalidate(myPageStatsProvider);
          state = state.copyWith(draftToFinalize: null, finalizeRateText: '');
          if (ref.read(workspaceReadStatusProvider(arg)).loaded.isEmpty) {
            ref.invalidate(tripCurrencyRevisionProvider(arg));
            return Result<String, Exception>.success(value);
          }
          var failed = false;
          try {
            final result = await ref
                .read(currentUserTripWorkspaceProvider(arg).notifier)
                .refreshSections(expenseSection, afterWrite: true);
            failed = result is Failure;
          } on Exception {
            failed = true;
          }
          if (!_viewerMatches(viewer)) return _accountChanged<String>();
          if (failed ||
              ref
                  .read(workspaceReadStatusProvider(arg))
                  .savedButRefreshFailed) {
            state = state.copyWith(message: '환율은 정했지만 새로 불러오지 못했어요.');
          }
          return Result.success(value);
        },
        failure: (error) => Result.failure(error),
      );
    } on Exception catch (error) {
      return Result.failure(error);
    } finally {
      if (_viewerMatches(viewer)) state = state.copyWith(isSaving: false);
      lease.close();
    }
  }

  /// Runs the backend preview and applies only the review returned by that
  /// exact request. A review can never be applied independently or reused.
  Future<Result<bool, Exception>> changeBaseCurrency() async {
    if (state.isSaving) {
      return Result.failure(Exception('기준 통화 변경이 이미 진행 중이에요.'));
    }
    final newBaseCurrency = state.selectedBaseCurrency;
    if (newBaseCurrency == null) {
      return Result.failure(Exception('새 기준 통화를 선택해 주세요.'));
    }
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return _accountChanged();
    final revision = _baseInputRevision;
    final rateTexts = Map<String, String>.unmodifiable(state.baseRateTexts);
    state = state.copyWith(
      isSaving: true,
      message: null,
      baseChangeReviewId: null,
    );
    final rates = <String, FxSnapshot>{};
    try {
      final ledgerResult = await ref.read(
        tripCurrencyLedgersProvider(arg).future,
      );
      if (!_operationMatches(viewer, revision, newBaseCurrency, rateTexts)) {
        return _staleBaseChange(viewer);
      }
      final originalCurrencies = ledgerResult.when(
        success:
            (ledgers) =>
                ledgers.map((ledger) => ledger.originalCurrency).toSet(),
        failure: (error) => throw error,
      );
      for (final currency in originalCurrencies) {
        rates[currency] =
            currency == newBaseCurrency
                ? FxSnapshot.sameCurrency()
                : FxSnapshot.manualActual(
                  rate: (rateTexts[currency] ?? '').trim(),
                );
      }
      final previewResult = await ref
          .read(currencyRepositoryProvider)
          .previewBaseCurrencyChange(
            tripId: arg,
            newBaseCurrency: newBaseCurrency,
            rates: rates,
          );
      if (!_operationMatches(viewer, revision, newBaseCurrency, rateTexts)) {
        return _staleBaseChange(viewer);
      }
      String? reviewId;
      Exception? previewError;
      previewResult.when(
        success: (value) => reviewId = value,
        failure: (error) => previewError = error,
      );
      if (previewError != null) {
        return _baseChangeFailure(previewError!, viewer);
      }
      final successfulReviewId = reviewId!;
      state = state.copyWith(baseChangeReviewId: successfulReviewId);

      final applyResult = await ref
          .read(currencyRepositoryProvider)
          .applyBaseCurrencyChange(successfulReviewId);
      bool? applied;
      Exception? applyError;
      applyResult.when(
        success: (value) => applied = value,
        failure: (error) => applyError = error,
      );
      if (applyError != null) {
        return _baseChangeFailure(applyError!, viewer);
      }
      if (applied != true) {
        return _baseChangeFailure(
          Exception('변경이 적용되지 않았어요. 다시 시도해 주세요.'),
          viewer,
        );
      }

      // A true apply response is the commit boundary. Viewer/input changes or
      // refresh failures after this point must never be reported as though the
      // database mutation was cancelled.
      // T8 metadata commits invalidate spending, not the caller a second time.
      if (_viewerMatches(viewer) &&
          (ref.read(workspaceReadStatusProvider(arg)).loaded.isEmpty ||
              !_operationMatches(
                viewer,
                revision,
                newBaseCurrency,
                rateTexts,
              ))) {
        ref.invalidate(myPageStatsProvider);
      }
      var refreshSucceeded = true;
      if (_operationMatches(viewer, revision, newBaseCurrency, rateTexts)) {
        try {
          await refresh();
        } on Exception catch (error) {
          refreshSucceeded = false;
          if (_operationMatches(viewer, revision, newBaseCurrency, rateTexts)) {
            state = state.copyWith(
              message: '기준 통화는 변경되었지만 화면 새로고침에 실패했어요: ${_errorText(error)}',
            );
          }
        }
      }
      if (refreshSucceeded &&
          _operationMatches(viewer, revision, newBaseCurrency, rateTexts)) {
        state = state.copyWith(baseChangeReviewId: null, message: null);
      }
      return const Result.success(true);
    } on Exception catch (error) {
      return _baseChangeFailure(error, viewer);
    } finally {
      if (!_disposed && _viewerMatches(viewer)) {
        state = state.copyWith(isSaving: false);
      }
    }
  }

  void retryCurrencyData() {
    ref.invalidate(currencyCatalogProvider);
    ref.invalidate(tripCurrencyLedgersProvider(arg));
    ref.invalidate(tripCurrencyDraftsProvider(arg));
    ref.invalidate(tripCurrencySummaryProvider(arg));
  }

  Future<void> refresh() async {
    if (ref.read(workspaceReadStatusProvider(arg)).loaded.isNotEmpty) {
      final result = await ref
          .read(currentUserTripWorkspaceProvider(arg).notifier)
          .refreshSections({
            WorkspaceSection.metadata,
            WorkspaceSection.expenses,
          }, afterWrite: true);
      if (result is Failure) throw Exception('변경된 통화 정보를 다시 불러와 주세요.');
      return;
    }
    retryCurrencyData();
    await ref
        .read(currentUserTripWorkspaceProvider(arg).notifier)
        .loadWorkspace(arg, includePhotos: false);
  }

  bool _viewerMatches(WorkspaceViewerIdentity expected) {
    if (_disposed) return false;
    final current = ref.read(currentWorkspaceViewerProvider);
    return current?.userId == expected.userId &&
        current?.generation == expected.generation;
  }

  bool _operationMatches(
    WorkspaceViewerIdentity viewer,
    int revision,
    String selectedCurrency,
    Map<String, String> rateTexts,
  ) =>
      !_disposed &&
      _viewerMatches(viewer) &&
      _baseInputRevision == revision &&
      state.selectedBaseCurrency == selectedCurrency &&
      _sameRates(state.baseRateTexts, rateTexts);

  Result<bool, Exception> _staleBaseChange(
    WorkspaceViewerIdentity expectedViewer,
  ) => _baseChangeFailure(
    Exception('입력 또는 로그인 정보가 변경되어 적용하지 않았어요.'),
    expectedViewer,
  );

  Result<bool, Exception> _baseChangeFailure(
    Exception error,
    WorkspaceViewerIdentity expectedViewer,
  ) {
    if (!_disposed && _viewerMatches(expectedViewer)) {
      state = state.copyWith(message: _errorText(error));
    }
    return Result.failure(error);
  }

  Result<T, Exception> _accountChanged<T>() =>
      Result.failure(Exception('로그인 사용자가 변경됐어요.'));
}

bool _sameRates(Map<String, String> left, Map<String, String> right) {
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (right[entry.key] != entry.value) return false;
  }
  return true;
}

String _errorText(Exception error) {
  final text = error.toString();
  return text.startsWith('Exception: ') ? text.substring(11) : text;
}

int _exponent(List<CurrencyCatalogEntry> catalog, String code) =>
    catalog
        .firstWhere(
          (entry) => entry.code == code && entry.active,
          orElse: () => throw FormatException('지원하지 않는 통화예요: $code'),
        )
        .exponent;

final globalCurrencyActionsProvider = NotifierProvider.autoDispose
    .family<GlobalCurrencyActions, GlobalCurrencyActionState, String>(
      GlobalCurrencyActions.new,
    );
