import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('one action previews then applies that successful review id', () async {
    final fixture = _fixture();
    final actions = fixture.actions;
    actions.beginBaseChange(
      currentBaseCurrency: 'KRW',
      currencies: const ['KRW', 'USD'],
    );
    actions.selectBaseCurrency('USD');
    actions.setBaseRate('KRW', '0.00077');

    final result = await actions.changeBaseCurrency();

    expect(result, const Result<bool, Exception>.success(true));
    expect(fixture.repository.events, ['preview', 'apply:review-1']);
    expect(fixture.repository.lastRates.keys, {'KRW'});
    expect(fixture.repository.lastRates['KRW']?.rate, '0.00077');
    expect(fixture.workspace.reloadCount, 1);
    fixture.dispose();
  });

  test('preview failure never applies and retains selected inputs', () async {
    final fixture = _fixture(
      repository: _CurrencyRepositoryFake(
        previewResult: Result.failure(Exception('manual review required')),
      ),
    );
    fixture.actions.beginBaseChange(
      currentBaseCurrency: 'KRW',
      currencies: const ['KRW', 'USD'],
    );
    fixture.actions.selectBaseCurrency('USD');
    fixture.actions.setBaseRate('KRW', '0.00077');

    final result = await fixture.actions.changeBaseCurrency();
    final state = fixture.container.read(
      globalCurrencyActionsProvider('trip-1'),
    );

    expect(result, isA<Failure<bool, Exception>>());
    expect(fixture.repository.events, ['preview']);
    expect(state.selectedBaseCurrency, 'USD');
    expect(state.baseRateTexts['KRW'], '0.00077');
    expect(state.message, 'manual review required');
    fixture.dispose();
  });

  test('apply failure retains inputs and explains the failure', () async {
    final fixture = _fixture(
      repository: _CurrencyRepositoryFake(
        applyResult: Result.failure(Exception('review expired')),
      ),
    );
    fixture.actions.beginBaseChange(
      currentBaseCurrency: 'KRW',
      currencies: const ['KRW'],
    );
    fixture.actions.selectBaseCurrency('USD');
    fixture.actions.setBaseRate('KRW', '0.00077');

    await fixture.actions.changeBaseCurrency();
    final state = fixture.container.read(
      globalCurrencyActionsProvider('trip-1'),
    );

    expect(fixture.repository.events, ['preview', 'apply:review-1']);
    expect(state.selectedBaseCurrency, 'USD');
    expect(state.baseRateTexts['KRW'], '0.00077');
    expect(state.message, 'review expired');
    fixture.dispose();
  });

  test('duplicate action is blocked while preview is in flight', () async {
    final preview = Completer<Result<String, Exception>>();
    final repository = _CurrencyRepositoryFake(previewFuture: preview.future);
    final fixture = _fixture(repository: repository);
    fixture.actions.beginBaseChange(
      currentBaseCurrency: 'KRW',
      currencies: const ['KRW'],
    );
    fixture.actions.selectBaseCurrency('USD');
    fixture.actions.setBaseRate('KRW', '0.00077');

    final first = fixture.actions.changeBaseCurrency();
    await repository.previewStarted.future.timeout(const Duration(seconds: 1));
    final duplicate = await fixture.actions.changeBaseCurrency();
    preview.complete(const Result.success('review-live'));
    await first;

    expect(duplicate, isA<Failure<bool, Exception>>());
    expect(repository.events, ['preview', 'apply:review-live']);
    fixture.dispose();
  });

  test(
    'changed inputs make an in-flight preview stale and prevent apply',
    () async {
      final preview = Completer<Result<String, Exception>>();
      final repository = _CurrencyRepositoryFake(previewFuture: preview.future);
      final fixture = _fixture(repository: repository);
      fixture.actions.beginBaseChange(
        currentBaseCurrency: 'KRW',
        currencies: const ['KRW'],
      );
      fixture.actions.selectBaseCurrency('USD');
      fixture.actions.setBaseRate('KRW', '0.00077');

      final pending = fixture.actions.changeBaseCurrency();
      await repository.previewStarted.future.timeout(
        const Duration(seconds: 1),
      );
      fixture.actions.setBaseRate('KRW', '0.00076');
      preview.complete(const Result.success('stale-review'));
      final result = await pending;

      expect(result, isA<Failure<bool, Exception>>());
      expect(repository.events, ['preview']);
      expect(
        fixture.container
            .read(globalCurrencyActionsProvider('trip-1'))
            .baseRateTexts['KRW'],
        '0.00076',
      );
      fixture.dispose();
    },
  );

  test(
    'account change and disposal cannot apply an in-flight review',
    () async {
      for (final disposeDuringRequest in [false, true]) {
        final preview = Completer<Result<String, Exception>>();
        final repository = _CurrencyRepositoryFake(
          previewFuture: preview.future,
        );
        final fixture = _fixture(repository: repository);
        fixture.actions.beginBaseChange(
          currentBaseCurrency: 'KRW',
          currencies: const ['KRW'],
        );
        fixture.actions.selectBaseCurrency('USD');
        fixture.actions.setBaseRate('KRW', '0.00077');
        final pending = fixture.actions.changeBaseCurrency();
        await repository.previewStarted.future.timeout(
          const Duration(seconds: 1),
        );
        if (disposeDuringRequest) {
          fixture.dispose();
        } else {
          fixture.viewer.state = const WorkspaceViewerIdentity(
            userId: 'viewer-b',
            generation: 2,
          );
        }
        preview.complete(const Result.success('stale-review'));
        expect(await pending, isA<Failure<bool, Exception>>());
        expect(repository.events, ['preview']);
        if (!disposeDuringRequest) {
          final replacementState = fixture.container.read(
            globalCurrencyActionsProvider('trip-1'),
          );
          expect(replacementState.message, isNull);
          expect(replacementState.selectedBaseCurrency, isNull);
          fixture.dispose();
        }
      }
    },
  );

  test(
    'post-apply input change during refresh still reports committed success',
    () async {
      final refresh = Completer<Result<TripWorkspace, Exception>>();
      final fixture = _fixture(refreshFuture: refresh.future);
      fixture.actions.beginBaseChange(
        currentBaseCurrency: 'KRW',
        currencies: const ['KRW'],
      );
      fixture.actions.selectBaseCurrency('USD');
      fixture.actions.setBaseRate('KRW', '0.00077');

      final pending = fixture.actions.changeBaseCurrency();
      await fixture.workspace.reloadStarted.future.timeout(
        const Duration(seconds: 1),
      );
      fixture.actions.setBaseRate('KRW', '0.00076');
      refresh.complete(const Result.success(_workspace));

      expect(await pending, const Result<bool, Exception>.success(true));
      expect(fixture.repository.events, ['preview', 'apply:review-1']);
      expect(
        fixture.container.read(globalCurrencyActionsProvider('trip-1')).message,
        isNull,
      );
      fixture.dispose();
    },
  );

  test(
    'post-apply account change during refresh does not write replacement state',
    () async {
      final refresh = Completer<Result<TripWorkspace, Exception>>();
      final fixture = _fixture(refreshFuture: refresh.future);
      fixture.actions.beginBaseChange(
        currentBaseCurrency: 'KRW',
        currencies: const ['KRW'],
      );
      fixture.actions.selectBaseCurrency('USD');
      fixture.actions.setBaseRate('KRW', '0.00077');

      final pending = fixture.actions.changeBaseCurrency();
      await fixture.workspace.reloadStarted.future.timeout(
        const Duration(seconds: 1),
      );
      fixture.viewer.state = const WorkspaceViewerIdentity(
        userId: 'viewer-b',
        generation: 2,
      );
      refresh.complete(const Result.success(_workspace));

      expect(await pending, const Result<bool, Exception>.success(true));
      final replacementState = fixture.container.read(
        globalCurrencyActionsProvider('trip-1'),
      );
      expect(replacementState.message, isNull);
      expect(replacementState.selectedBaseCurrency, isNull);
      fixture.dispose();
    },
  );

  test(
    'zero-expense trip uses the repository contract with empty rates',
    () async {
      final fixture = _fixture(ledgers: const []);
      fixture.actions.beginBaseChange(
        currentBaseCurrency: 'KRW',
        currencies: const ['KRW'],
      );
      fixture.actions.selectBaseCurrency('JPY');

      final result = await fixture.actions.changeBaseCurrency();

      expect(result, const Result<bool, Exception>.success(true));
      expect(fixture.repository.lastRates, isEmpty);
      expect(fixture.repository.events, ['preview', 'apply:review-1']);
      fixture.dispose();
    },
  );
}

_Fixture _fixture({
  _CurrencyRepositoryFake? repository,
  List<ExpenseCurrencyLedger>? ledgers,
  Future<Result<TripWorkspace, Exception>>? refreshFuture,
}) {
  final viewer = StateProvider<WorkspaceViewerIdentity?>(
    (ref) => const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
  );
  final resolvedRepository = repository ?? _CurrencyRepositoryFake();
  final container = ProviderContainer(
    overrides: [
      currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
      currencyRepositoryProvider.overrideWithValue(resolvedRepository),
      tripCurrencyLedgersProvider.overrideWith(
        (ref, tripId) async => Result.success(ledgers ?? [_ledger]),
      ),
      currentUserTripWorkspaceProvider.overrideWith(
        () => _WorkspaceFake(refreshFuture: refreshFuture),
      ),
    ],
  );
  final subscription = container.listen(
    globalCurrencyActionsProvider('trip-1'),
    (_, _) {},
    fireImmediately: true,
  );
  return _Fixture(
    container: container,
    subscription: subscription,
    viewer: container.read(viewer.notifier),
    repository: resolvedRepository,
    actions: container.read(globalCurrencyActionsProvider('trip-1').notifier),
    workspace:
        container.read(currentUserTripWorkspaceProvider('trip-1').notifier)
            as _WorkspaceFake,
  );
}

class _Fixture {
  _Fixture({
    required this.container,
    required this.subscription,
    required this.viewer,
    required this.repository,
    required this.actions,
    required this.workspace,
  });

  final ProviderContainer container;
  final ProviderSubscription<GlobalCurrencyActionState> subscription;
  final StateController<WorkspaceViewerIdentity?> viewer;
  final _CurrencyRepositoryFake repository;
  final GlobalCurrencyActions actions;
  final _WorkspaceFake workspace;

  void dispose() {
    subscription.close();
    container.dispose();
  }
}

class _WorkspaceFake extends CurrentUserTripWorkspaceViewModel {
  _WorkspaceFake({this.refreshFuture});

  final Future<Result<TripWorkspace, Exception>>? refreshFuture;
  final Completer<void> reloadStarted = Completer<void>();
  var reloadCount = 0;

  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);

  @override
  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) async {
    reloadCount += 1;
    if (!reloadStarted.isCompleted) reloadStarted.complete();
    return refreshFuture == null
        ? const Result.success(_workspace)
        : await refreshFuture!;
  }
}

class _CurrencyRepositoryFake extends CurrencyRepository {
  _CurrencyRepositoryFake({
    this.previewResult = const Result.success('review-1'),
    this.applyResult = const Result.success(true),
    this.previewFuture,
  }) : super(
         client: SupabaseClient(
           'https://fixture.supabase.co',
           'fixture-key',
           authOptions: const AuthClientOptions(autoRefreshToken: false),
         ),
       );

  final Result<String, Exception> previewResult;
  final Result<bool, Exception> applyResult;
  final Future<Result<String, Exception>>? previewFuture;
  final List<String> events = [];
  final Completer<void> previewStarted = Completer<void>();
  Map<String, FxSnapshot> lastRates = const {};

  @override
  Future<Result<String, Exception>> previewBaseCurrencyChange({
    required String tripId,
    required String newBaseCurrency,
    required Map<String, FxSnapshot> rates,
  }) async {
    events.add('preview');
    if (!previewStarted.isCompleted) previewStarted.complete();
    lastRates = Map.unmodifiable(rates);
    return previewFuture == null ? previewResult : await previewFuture!;
  }

  @override
  Future<Result<bool, Exception>> applyBaseCurrencyChange(
    String reviewId,
  ) async {
    events.add('apply:$reviewId');
    return applyResult;
  }
}

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-1',
    title: 'Trip',
    startDate: '2026-09-12',
    endDate: '2026-09-13',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

final _ledger = ExpenseCurrencyLedger(
  expenseId: 'expense-1',
  tripId: 'trip-1',
  originalAmountMinor: BigInt.one,
  originalCurrency: 'KRW',
  baseAmountMinor: BigInt.one,
  baseCurrency: 'KRW',
  fx: FxSnapshot.sameCurrency(),
  confirmedBy: null,
  confirmedAt: DateTime.utc(2026),
);
