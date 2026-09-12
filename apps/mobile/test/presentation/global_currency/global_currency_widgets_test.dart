import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/currency_amount_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_summary_card.dart';

void main() {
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
      expect(find.textContaining('≈'), findsOneWidget);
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
      expect(find.text('KRW 1300'), findsOneWidget);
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
