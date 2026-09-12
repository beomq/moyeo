import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'changing selection or rate invalidates an existing conversion preview',
    () async {
      final viewer = StateProvider<WorkspaceViewerIdentity?>(
        (ref) =>
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
      );
      final repository = _PreviewCurrencyRepository();
      final container = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(viewer),
          ),
          currencyRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        globalCurrencyActionsProvider('trip-1'),
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final actions = container.read(
        globalCurrencyActionsProvider('trip-1').notifier,
      );

      actions.beginBaseChange(
        currentBaseCurrency: 'KRW',
        currencies: const ['KRW', 'USD'],
      );
      actions.setBaseRate('USD', '1300');
      await actions.previewBaseChange();
      expect(
        container
            .read(globalCurrencyActionsProvider('trip-1'))
            .baseChangeReviewId,
        'review-1',
      );

      actions.selectBaseCurrency('USD');
      var state = container.read(globalCurrencyActionsProvider('trip-1'));
      expect(state.baseChangeReviewId, isNull);
      expect(state.baseRateTexts['USD'], '1');
      expect(state.baseRateTexts['KRW'], isEmpty);

      actions.setBaseRate('KRW', '0.00077');
      await actions.previewBaseChange();
      actions.setBaseRate('KRW', '0.00076');
      state = container.read(globalCurrencyActionsProvider('trip-1'));
      expect(state.baseChangeReviewId, isNull);
    },
  );

  test(
    'preview sends exactly distinct immutable ledger currency rate keys',
    () async {
      final viewer = StateProvider<WorkspaceViewerIdentity?>(
        (ref) =>
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
      );
      final repository = _PreviewCurrencyRepository(
        ledgerOriginalCurrencies: const ['CHF', 'CHF'],
      );
      final container = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(viewer),
          ),
          currencyRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        globalCurrencyActionsProvider('trip-1'),
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final actions = container.read(
        globalCurrencyActionsProvider('trip-1').notifier,
      );

      actions.beginBaseChange(
        currentBaseCurrency: 'KRW',
        currencies: const ['KRW', 'CHF', 'CHF'],
      );
      actions.selectBaseCurrency('USD');
      actions.setBaseRate('CHF', '1.25');
      await actions.previewBaseChange();

      expect(repository.lastRates.keys.toSet(), const {'CHF'});
      expect(repository.lastRates, hasLength(1));
      expect(repository.lastRates['CHF']?.kind, FxKind.manualActual);

      actions.selectBaseCurrency('CHF');
      await actions.previewBaseChange();

      expect(repository.lastRates.keys.toSet(), const {'CHF'});
      expect(repository.lastRates, hasLength(1));
      expect(repository.lastRates['CHF']?.kind, FxKind.sameCurrency);
    },
  );

  test(
    'viewer generation change resets review and draft business state',
    () async {
      final viewer = StateProvider<WorkspaceViewerIdentity?>(
        (ref) =>
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
      );
      final container = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(viewer),
          ),
          currencyRepositoryProvider.overrideWithValue(
            _PreviewCurrencyRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        globalCurrencyActionsProvider('trip-1'),
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final actions = container.read(
        globalCurrencyActionsProvider('trip-1').notifier,
      );
      actions.beginBaseChange(
        currentBaseCurrency: 'KRW',
        currencies: const ['KRW', 'USD'],
      );
      actions.beginFinalizeDraft(_draft, 'KRW');

      container.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: 'viewer-b',
        generation: 2,
      );

      final state = container.read(globalCurrencyActionsProvider('trip-1'));
      expect(state.selectedBaseCurrency, isNull);
      expect(state.draftToFinalize, isNull);
      expect(state.baseChangeReviewId, isNull);
    },
  );
}

final _draft = ExpenseCurrencyDraft(
  id: 'draft-1',
  tripId: 'trip-1',
  scheduleId: null,
  placeId: null,
  title: 'Dinner',
  originalAmountMinor: BigInt.from(1000),
  originalCurrency: 'USD',
  paidBy: 'viewer-a',
  expenseDate: '2026-09-12',
  memo: null,
  usageType: ExpenseUsageType.shared,
  participantIds: const ['viewer-a'],
  createdBy: 'viewer-a',
  idempotencyKey: 'draft-key',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

class _PreviewCurrencyRepository extends CurrencyRepository {
  _PreviewCurrencyRepository({
    this.ledgerOriginalCurrencies = const ['KRW', 'USD'],
  }) : super(
         client: SupabaseClient(
           'https://fixture.supabase.co',
           'fixture-key',
           authOptions: const AuthClientOptions(autoRefreshToken: false),
         ),
       );

  final List<String> ledgerOriginalCurrencies;
  var previews = 0;
  Map<String, FxSnapshot> lastRates = const {};

  @override
  Future<Result<List<ExpenseCurrencyLedger>, Exception>> listLedgers(
    String tripId,
  ) async => Result.success([
    for (final (index, currency) in ledgerOriginalCurrencies.indexed)
      ExpenseCurrencyLedger(
        expenseId: 'expense-$index',
        tripId: tripId,
        originalAmountMinor: BigInt.one,
        originalCurrency: currency,
        baseAmountMinor: BigInt.one,
        baseCurrency: 'KRW',
        fx:
            currency == 'KRW'
                ? FxSnapshot.sameCurrency()
                : FxSnapshot.manualActual(rate: '1'),
        confirmedBy: null,
        confirmedAt: DateTime.utc(2026),
      ),
  ]);

  @override
  Future<Result<String, Exception>> previewBaseCurrencyChange({
    required String tripId,
    required String newBaseCurrency,
    required Map<String, FxSnapshot> rates,
  }) async {
    previews += 1;
    lastRates = Map.unmodifiable(rates);
    return Result.success('review-$previews');
  }
}
