import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('loading and both error layers expose no currency data', () {
    const loading = AsyncLoading<Result<List<int>, Exception>>();
    final transportError = AsyncError<Result<List<int>, Exception>>(
      Exception('transport'),
      StackTrace.current,
    );
    final resultError = AsyncData<Result<List<int>, Exception>>(
      Result.failure(Exception('query')),
    );

    expect(currencyDataOrNull(loading), isNull);
    expect(currencyDataOrNull(transportError), isNull);
    expect(currencyDataOrNull(resultError), isNull);
    expect(currencyLoadFailed(loading), isFalse);
    expect(currencyLoadFailed(transportError), isTrue);
    expect(currencyLoadFailed(resultError), isTrue);
  });

  test(
    'viewer generation switch clears trip currency data and ignores stale completion',
    () async {
      final repository = _ControlledCurrencyRepository();
      final viewer = StateProvider<WorkspaceViewerIdentity?>(
        (ref) =>
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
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
        tripCurrencyLedgersProvider('trip-1'),
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);

      await repository.waitForLedgerCall(0);
      container.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: 'viewer-b',
        generation: 2,
      );
      expect(
        container.read(tripCurrencyLedgersProvider('trip-1')),
        isA<AsyncLoading<Result<List<ExpenseCurrencyLedger>, Exception>>>(),
      );
      await repository.waitForLedgerCall(1);

      repository.completeLedger(0, [_ledger('expense-a')]);
      await repository.completionProcessed(0);
      expect(
        currencyDataOrNull(
          container.read(tripCurrencyLedgersProvider('trip-1')),
        ),
        isNull,
      );

      repository.completeLedger(1, [_ledger('expense-b')]);
      await repository.completionProcessed(1);
      expect(
        currencyDataOrNull(
          container.read(tripCurrencyLedgersProvider('trip-1')),
        )?.map((ledger) => ledger.expenseId),
        ['expense-b'],
      );
    },
  );
}

ExpenseCurrencyLedger _ledger(String expenseId) => ExpenseCurrencyLedger(
  expenseId: expenseId,
  tripId: 'trip-1',
  originalAmountMinor: BigInt.one,
  originalCurrency: 'KRW',
  baseAmountMinor: BigInt.one,
  baseCurrency: 'KRW',
  fx: FxSnapshot.sameCurrency(),
  confirmedBy: 'viewer',
  confirmedAt: DateTime.utc(2026),
);

class _ControlledCurrencyRepository extends CurrencyRepository {
  _ControlledCurrencyRepository()
    : super(
        client: SupabaseClient(
          'https://fixture.supabase.co',
          'fixture-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final _ledgerCalls =
      <Completer<Result<List<ExpenseCurrencyLedger>, Exception>>>[];
  final _started = <Completer<void>>[];
  final _processed = <Completer<void>>[];

  @override
  Future<Result<List<ExpenseCurrencyLedger>, Exception>> listLedgers(
    String tripId,
  ) async {
    final call = Completer<Result<List<ExpenseCurrencyLedger>, Exception>>();
    final index = _ledgerCalls.length;
    final processed = Completer<void>();
    _ledgerCalls.add(call);
    _processed.add(processed);
    _startedAt(index).complete();
    final result = await call.future;
    scheduleMicrotask(processed.complete);
    return result;
  }

  Future<void> waitForLedgerCall(int index) => _startedAt(index).future;

  Completer<void> _startedAt(int index) {
    while (_started.length <= index) {
      _started.add(Completer<void>());
    }
    return _started[index];
  }

  void completeLedger(int index, List<ExpenseCurrencyLedger> ledgers) {
    _ledgerCalls[index].complete(Result.success(ledgers));
  }

  Future<void> completionProcessed(int index) => _processed[index].future;
}
