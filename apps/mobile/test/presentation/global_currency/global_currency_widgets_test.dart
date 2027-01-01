import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/currency_amount_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_base_currency_review_sheet.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_summary_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('empty draft panel needs no ledger or summary and occupies no space', (
    tester,
  ) async {
    var summaryReads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyCatalogProvider.overrideWith(
            (_) async => const Result.success(<CurrencyCatalogEntry>[]),
          ),
          tripCurrencyDraftsProvider.overrideWith(
            (_, _) async => const Result.success(<ExpenseCurrencyDraft>[]),
          ),
          tripCurrencyLedgersProvider.overrideWith(
            (_, _) async => Result.failure(Exception('not needed')),
          ),
          tripCurrencySummaryProvider.overrideWith((_, _) async {
            summaryReads++;
            return Result.failure(Exception('not needed'));
          }),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const Scaffold(body: TripCurrencyPanel(workspace: _workspace)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(summaryReads, 0);
    expect(find.byType(TripCurrencySummaryCard), findsNothing);
    expect(tester.getSize(find.byType(TripCurrencyPanel)).height, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('currency panel renders transport errors without throwing', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyCatalogProvider.overrideWith(
            (ref) =>
                Future<Result<List<CurrencyCatalogEntry>, Exception>>.error(
                  Exception('catalog transport'),
                ),
          ),
          tripCurrencyLedgersProvider.overrideWith(
            (ref, tripId) => Future.value(Result.failure(Exception('ledger'))),
          ),
          tripCurrencyDraftsProvider.overrideWith(
            (ref, tripId) => Future.value(Result.failure(Exception('draft'))),
          ),
          tripCurrencySummaryProvider.overrideWith(
            (ref, tripId) => Future.value(Result.failure(Exception('summary'))),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const Scaffold(body: TripCurrencyPanel(workspace: _workspace)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('통화 원장을 불러오지 못했습니다.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'incomplete backend summary never renders a final settlement claim',
    (tester) async {
      await _pump(
        tester,
        TripCurrencySummaryCard(
          summary: TripCurrencySummary(
            baseCurrency: 'KWD',
            confirmedTotalMinor: BigInt.one,
            draftCount: BigInt.one,
            isComplete: false,
          ),
          baseExponent: 3,
          legacyOrMissingShareCount: 1,
        ),
      );

      expect(find.text('합계 불완전'), findsOneWidget);
      expect(find.textContaining('최종 정산'), findsNothing);
      expect(find.textContaining('KWD 0.001'), findsOneWidget);
    },
  );

  testWidgets('non-owner summary never exposes base-currency mutation', (
    tester,
  ) async {
    await _pump(
      tester,
      TripCurrencySummaryCard(
        summary: TripCurrencySummary(
          baseCurrency: 'KRW',
          confirmedTotalMinor: BigInt.zero,
          draftCount: BigInt.zero,
          isComplete: true,
        ),
        baseExponent: 0,
        legacyOrMissingShareCount: 0,
        isOwner: false,
        onChangeBaseCurrency: () {},
      ),
    );

    expect(find.text('기준 통화 검토'), findsNothing);
  });

  testWidgets(
    'loading currency data preserves legacy settlement presentation',
    (tester) async {
      await _pump(
        tester,
        ExpenseItemCard(
          expense: _legacyExpense.copyWith(settlementStatus: 'settled'),
          workspace: _workspace,
          userBaseCurrency: 'KRW',
          rates: const {'GBP': 0.0006},
        ),
      );

      expect(find.text('정산 완료'), findsOneWidget);
      expect(find.text('이전 기록 검토'), findsNothing);
      expect(find.textContaining('실시간 환산은 정산값이 아닙니다'), findsNothing);
      expect(find.textContaining('약'), findsOneWidget);
    },
  );

  testWidgets(
    'public legacy card is labelled for review instead of silently relabelled',
    (tester) async {
      await _pump(
        tester,
        ExpenseItemCard(
          expense: _legacyExpense,
          workspace: _workspace,
          userBaseCurrency: 'KRW',
          rates: const {'GBP': 0.0006},
          currencyLedgerLookupComplete: true,
        ),
      );

      expect(find.text('이전 기록 검토'), findsOneWidget);
      expect(find.textContaining('실시간 환산은 정산값이 아닙니다'), findsOneWidget);
    },
  );

  testWidgets('owner summary also omits trip base-currency controls', (
    tester,
  ) async {
    await _pump(
      tester,
      TripCurrencySummaryCard(
        summary: TripCurrencySummary(
          baseCurrency: 'JPY',
          confirmedTotalMinor: BigInt.from(1000),
          draftCount: BigInt.zero,
          isComplete: true,
        ),
        baseExponent: 0,
        legacyOrMissingShareCount: 0,
        displayCurrency: 'KRW',
        displayRates: const {'JPY': 0.1},
        isOwner: true,
        onChangeBaseCurrency: () {},
      ),
    );

    expect(find.textContaining('기준통화'), findsNothing);
    expect(find.text('JPY 1,000'), findsOneWidget);
    expect(find.text('약 ₩10,000'), findsOneWidget);
  });

  testWidgets(
    'ledger item keeps local original prominent and estimates KRW separately',
    (tester) async {
      await _pump(
        tester,
        ExpenseItemCard(
          expense: _legacyExpense.copyWith(
            currency: 'JPY',
            totalAmount: 1000,
            amountBase: 1000,
          ),
          workspace: _workspace,
          userBaseCurrency: 'KRW',
          rates: const {'JPY': 0.1},
          currencyLedgerLookupComplete: true,
          currencyCatalog: const [
            CurrencyCatalogEntry(code: 'JPY', exponent: 0, active: true),
            CurrencyCatalogEntry(code: 'USD', exponent: 2, active: true),
            CurrencyCatalogEntry(code: 'KRW', exponent: 0, active: true),
          ],
          currencyLedger: ExpenseCurrencyLedger(
            expenseId: 'legacy',
            tripId: 'trip',
            originalAmountMinor: BigInt.from(1000),
            originalCurrency: 'JPY',
            baseAmountMinor: BigInt.from(10),
            baseCurrency: 'USD',
            fx: FxSnapshot.manualActual(rate: '0.01'),
            confirmedBy: 'a',
            confirmedAt: DateTime.utc(2026, 9, 12),
          ),
        ),
      );

      expect(find.text('JPY 1,000'), findsOneWidget);
      expect(find.text('약 ₩10,000'), findsOneWidget);
      expect(find.text('USD 0.10'), findsNothing);
    },
  );

  testWidgets('ledger item states when KRW FX is unavailable', (tester) async {
    await _pump(
      tester,
      ExpenseItemCard(
        expense: _legacyExpense.copyWith(currency: 'JPY'),
        workspace: _workspace,
        userBaseCurrency: 'KRW',
        rates: const {},
        currencyLedgerLookupComplete: true,
        currencyCatalog: const [
          CurrencyCatalogEntry(code: 'JPY', exponent: 0, active: true),
          CurrencyCatalogEntry(code: 'USD', exponent: 2, active: true),
        ],
        currencyLedger: ExpenseCurrencyLedger(
          expenseId: 'legacy',
          tripId: 'trip',
          originalAmountMinor: BigInt.from(1000),
          originalCurrency: 'JPY',
          baseAmountMinor: BigInt.from(10),
          baseCurrency: 'USD',
          fx: FxSnapshot.manualActual(rate: '0.01'),
          confirmedBy: 'a',
          confirmedAt: DateTime.utc(2026, 9, 12),
        ),
      ),
    );

    expect(find.text('KRW 환산 정보 없음'), findsOneWidget);
  });

  testWidgets(
    'base change uses only trip city currencies in a checklist sheet',
    (tester) async {
      await _pumpBaseSheet(
        tester,
        workspace: _workspace.copyWith(expenses: const []),
        destinationCurrencies: const {'USD', 'JPY'},
      );

      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(find.textContaining('그대로 표시만 합니다'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('base-currency-selector')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('base-currency-choice-USD')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('base-currency-choice-JPY')),
        findsOneWidget,
      );
      expect(find.text('EUR'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('base-currency-choice-USD')));
      await tester.pumpAndSettle();

      final submit = tester.widget<FilledButton>(
        find.byKey(const ValueKey('base-change-submit')),
      );
      expect(submit.onPressed, isNotNull);
      expect(
        find.widgetWithText(FilledButton, '기준 통화 변경'),
        findsOneWidget,
      );
    },
  );

  testWidgets('legacy expense without provenance clearly blocks base change', (
    tester,
  ) async {
    await _pumpBaseSheet(
      tester,
      workspace: _workspace,
      destinationCurrencies: const {'USD'},
    );
    await tester.tap(find.byKey(const ValueKey('base-currency-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('base-currency-choice-USD')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('base-change-legacy-block')),
      findsOneWidget,
    );
    final submit = tester.widget<FilledButton>(
      find.byKey(const ValueKey('base-change-submit')),
    );
    expect(submit.onPressed, isNull);
  });

  testWidgets(
    'ledger card renders exact original and base minor precision with provenance',
    (tester) async {
      await _pump(
        tester,
        CurrencyAmountCard(
          title: 'Kuwait coffee',
          originalAmountMinor: BigInt.one,
          originalCurrency: 'KWD',
          originalExponent: 3,
          baseAmountMinor: BigInt.from(1300),
          baseCurrency: 'KRW',
          baseExponent: 0,
          fx: FxSnapshot.manualActual(rate: '1300'),
        ),
      );

      expect(find.text('KWD 0.001'), findsOneWidget);
      expect(find.text('KWD 1 = KRW 1300'), findsOneWidget);
      expect(find.text('KRW 1,300'), findsOneWidget);
      expect(find.textContaining('직접 입력'), findsOneWidget);
    },
  );
}

const _legacyExpense = Expense(
  id: 'legacy',
  tripId: 'trip',
  title: 'Legacy GBP',
  totalAmount: 10,
  currency: 'GBP',
  fxRate: 1,
  amountBase: 10,
  paidBy: 'a',
  createdBy: 'a',
  visibility: ExpenseVisibility.trip,
  splitType: 'equal',
  expenseDate: '2026-09-12',
  note: '',
  payerType: 'individual',
  payMethod: 'cash',
  isDeposit: false,
  splitMembers: ['a'],
  paymentType: 'personal',
);

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: 'Trip',
    startDate: '2026-09-12',
    endDate: '2026-09-13',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [TripMember(id: 'a', name: 'A', role: 'owner', status: 'accepted')],
  places: [],
  schedules: [],
  expenses: [_legacyExpense],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

Future<void> _pumpBaseSheet(
  WidgetTester tester, {
  required TripWorkspace workspace,
  required Set<String> destinationCurrencies,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(_owner),
        currencyCatalogProvider.overrideWith(
          (_) async => const Result.success([
            CurrencyCatalogEntry(code: 'KRW', exponent: 0, active: true),
            CurrencyCatalogEntry(code: 'USD', exponent: 2, active: true),
            CurrencyCatalogEntry(code: 'JPY', exponent: 0, active: true),
            CurrencyCatalogEntry(code: 'EUR', exponent: 2, active: true),
          ]),
        ),
        tripCurrencyLedgersProvider.overrideWith(
          (_, __) async => const Result.success([]),
        ),
        tripDestinationCurrenciesProvider.overrideWith(
          (_, __) async => Result.success(destinationCurrencies.toList()),
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: FilledButton(
                  onPressed:
                      () => showTripBaseCurrencyReviewSheet(
                        context: context,
                        workspace: workspace,
                      ),
                  child: const Text('열기'),
                ),
              ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('열기'));
  await tester.pumpAndSettle();
}

const _owner = User(
  id: 'a',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-01-01T00:00:00Z',
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  await tester.pumpWidget(
    MaterialApp(theme: lightTheme, home: Scaffold(body: child)),
  );
}
