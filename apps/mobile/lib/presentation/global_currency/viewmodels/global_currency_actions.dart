import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_currency_requests.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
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
  @override
  GlobalCurrencyActionState build(String arg) {
    ref.watch(currentWorkspaceViewerProvider);
    return const GlobalCurrencyActionState();
  }

  void beginFinalizeDraft(ExpenseCurrencyDraft draft, String baseCurrency) {
    state = state.copyWith(
      draftToFinalize: draft,
      finalizeRateText: draft.originalCurrency == baseCurrency ? '1' : '',
      message: null,
    );
  }

  void setFinalizeRate(String value) {
    state = state.copyWith(finalizeRateText: value, message: null);
  }

  void beginBaseChange({
    required String currentBaseCurrency,
    required Iterable<String> currencies,
  }) {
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
    final draft = state.draftToFinalize;
    if (draft == null) {
      return Result.failure(Exception('확정할 환율 초안을 다시 선택해 주세요.'));
    }
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return _accountChanged();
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
      return result.when(
        success: (value) async {
          await refresh();
          state = state.copyWith(draftToFinalize: null, finalizeRateText: '');
          return Result.success(value);
        },
        failure: (error) => Result.failure(error),
      );
    } on Exception catch (error) {
      return Result.failure(error);
    } finally {
      if (_viewerMatches(viewer)) state = state.copyWith(isSaving: false);
    }
  }

  Future<Result<String, Exception>> previewBaseChange() async {
    final newBaseCurrency = state.selectedBaseCurrency;
    if (newBaseCurrency == null) {
      return Result.failure(Exception('새 기준 통화를 선택해 주세요.'));
    }
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return _accountChanged();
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
                  rate: (state.baseRateTexts[currency] ?? '').trim(),
                );
      }
      if (!_viewerMatches(viewer)) return _accountChanged();
      final result = await ref
          .read(currencyRepositoryProvider)
          .previewBaseCurrencyChange(
            tripId: arg,
            newBaseCurrency: newBaseCurrency,
            rates: rates,
          );
      if (!_viewerMatches(viewer)) return _accountChanged();
      return result.when(
        success: (reviewId) {
          state = state.copyWith(baseChangeReviewId: reviewId);
          return Result.success(reviewId);
        },
        failure: Result.failure,
      );
    } on Exception catch (error) {
      return Result.failure(error);
    } finally {
      if (_viewerMatches(viewer)) state = state.copyWith(isSaving: false);
    }
  }

  Future<Result<bool, Exception>> applyBaseChange() async {
    final reviewId = state.baseChangeReviewId;
    if (reviewId == null) {
      return Result.failure(Exception('먼저 기준 통화 변경을 검토해 주세요.'));
    }
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return _accountChanged();
    state = state.copyWith(isSaving: true, message: null);
    try {
      if (!_viewerMatches(viewer)) return _accountChanged();
      final result = await ref
          .read(currencyRepositoryProvider)
          .applyBaseCurrencyChange(reviewId);
      if (!_viewerMatches(viewer)) return _accountChanged();
      return result.when(
        success: (applied) async {
          if (applied) await refresh();
          return Result.success(applied);
        },
        failure: Result.failure,
      );
    } finally {
      if (_viewerMatches(viewer)) state = state.copyWith(isSaving: false);
    }
  }

  void retryCurrencyData() {
    ref.invalidate(currencyCatalogProvider);
    ref.invalidate(tripCurrencyLedgersProvider(arg));
    ref.invalidate(tripCurrencyDraftsProvider(arg));
    ref.invalidate(tripCurrencySummaryProvider(arg));
  }

  Future<void> refresh() async {
    retryCurrencyData();
    await ref
        .read(currentUserTripWorkspaceProvider(arg).notifier)
        .loadWorkspace(arg, includePhotos: false);
  }

  bool _viewerMatches(WorkspaceViewerIdentity expected) {
    final current = ref.read(currentWorkspaceViewerProvider);
    return current?.userId == expected.userId &&
        current?.generation == expected.generation;
  }

  Result<T, Exception> _accountChanged<T>() =>
      Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
}

int _exponent(List<CurrencyCatalogEntry> catalog, String code) =>
    catalog
        .firstWhere(
          (entry) => entry.code == code && entry.active,
          orElse: () => throw FormatException('지원하지 않는 통화입니다: $code'),
        )
        .exponent;

final globalCurrencyActionsProvider = NotifierProvider.autoDispose
    .family<GlobalCurrencyActions, GlobalCurrencyActionState, String>(
      GlobalCurrencyActions.new,
    );
