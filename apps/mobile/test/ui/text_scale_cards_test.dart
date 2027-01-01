import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

import '../support/golden_fonts.dart';

const _visit = ScheduleItem(
  id: 'visit',
  tripId: 'trip',
  title: '우에노 공원 산책과 도쿄 국립박물관 관람',
  description: '',
  startAt: null,
  endAt: null,
  sortOrder: 1,
  createdBy: 'owner',
  status: 'confirmed',
);

const _meal = Expense(
  id: 'meal',
  tripId: 'trip',
  title: '공동 식사',
  totalAmount: 370350000,
  currency: 'KRW',
  fxRate: 1,
  amountBase: 370350000,
  paidBy: 'owner',
  createdBy: 'owner',
  visibility: ExpenseVisibility.trip,
  splitType: 'equal',
  expenseDate: '2026-07-16',
  note: '',
  payerType: 'shared',
  payMethod: 'cash',
  isDeposit: false,
  splitMembers: ['owner'],
);

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: '도쿄 여행',
    startDate: '2026-07-16',
    endDate: '2026-07-16',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(
      id: 'owner',
      name: '여행을준비한동행',
      role: 'owner',
      status: 'accepted',
    ),
  ],
  places: [],
  schedules: [_visit],
  expenses: [_meal],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

void main() {
  setUpAll(loadGoldenFonts);

  for (final scale in [1.0, 1.1, 1.2]) {
    testWidgets('timeline title fits beside delete at $scale', (tester) async {
      await _pumpCard(
        tester,
        scale,
        ScheduleTimelineItemCard(
          memo: WorkspaceMemo(_workspace),
          item: _visit,
          index: 0,
          total: 1,
          day: _meal.expenseDate,
          compact: false,
          isViewer: false,
          allDaySchedules: const [_visit],
          currentUserId: _visit.createdBy,
          onDelete: () {},
        ),
      );

      _expectVisible(tester, _visit.title);
      final delete = find.byTooltip('삭제').hitTestable();
      expect(delete, findsOneWidget);
      final target = tester.getRect(delete);
      expect(target.shortestSide, greaterThanOrEqualTo(44));
      expect(tester.getRect(find.text(_visit.title)).overlaps(target), isFalse);
    });

    testWidgets('expense keeps payer beside a large amount at $scale', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        scale,
        ExpenseItemCard(
          expense: _meal,
          workspace: _workspace,
          userBaseCurrency: 'KRW',
          rates: const {},
          currencyCatalog: const [
            CurrencyCatalogEntry(code: 'KRW', exponent: 0, active: true),
          ],
          currencyLedger: ExpenseCurrencyLedger(
            expenseId: _meal.id,
            tripId: _meal.tripId,
            originalAmountMinor: BigInt.from(370350000),
            originalCurrency: 'KRW',
            baseAmountMinor: BigInt.from(370350000),
            baseCurrency: 'KRW',
            fx: FxSnapshot.sameCurrency(),
            confirmedBy: null,
            confirmedAt: DateTime.utc(2026, 7, 16),
          ),
        ),
      );

      _expectVisible(tester, _meal.title);
      _expectVisible(tester, 'KRW 370,350,000');
      _expectVisible(tester, '2026-07-16 · 여행을준비한동행');
    });
  }
}

void _expectVisible(WidgetTester tester, String label) {
  final text = find.text(label).hitTestable();
  expect(text, findsOneWidget, reason: label);
  final paragraph = tester.renderObject<RenderParagraph>(text);
  expect(paragraph.didExceedMaxLines, isFalse, reason: label);
}

Future<void> _pumpCard(WidgetTester tester, double scale, Widget card) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(466, 678),
          textScaler: TextScaler.linear(scale),
        ),
        child: Builder(
          builder:
              (context) => applyAppTextScale(
                context,
                Scaffold(
                  // Folded width minus the 84px strip and two 16px margins.
                  body: SizedBox(width: 350, child: card),
                ),
              ),
        ),
      ),
    ),
  );
}
