import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_badges.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';

import '../../core/util/settlement_contract_test.dart' as fixture;

void _expectReadable(WidgetTester tester, String label) {
  final text = find.text(label);
  final foreground = tester.widget<Text>(text).style!.color!;
  final box = find.ancestor(of: text, matching: find.byType(DecoratedBox));
  final decoration = tester.widget<DecoratedBox>(box.first).decoration;
  final tint = (decoration as BoxDecoration).color!;
  final surface = tester.widget<Card>(find.byType(Card)).color!;
  final background = Color.alphaBlend(tint, surface);
  final a = foreground.computeLuminance() + 0.05;
  final b = background.computeLuminance() + 0.05;
  expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5), reason: label);
}

void main() {
  const trip = ExpenseVisibility.trip, private = ExpenseVisibility.private;

  for (final theme in [lightTheme, darkTheme]) {
    testWidgets('공동 지출 배지의 글자가 바탕과 구분된다 · ${theme.brightness.name}', (
      tester,
    ) async {
      final expense = SettlementExpenseRow.fromJson(
        fixture.expense(3, 5),
      ).expense.copyWith(paymentType: 'personal', visibility: trip);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(body: ExpenseUsageBadge(expense: expense)),
        ),
      );

      final label = find.text('공동 지출 (정산 대상)');
      final box = find.ancestor(of: label, matching: find.byType(DecoratedBox));
      final decoration = tester.widget<DecoratedBox>(box.first).decoration;
      final background = (decoration as BoxDecoration).color!;
      final foreground = tester.widget<Text>(label).style!.color!;
      final a = foreground.computeLuminance() + 0.05;
      final b = background.computeLuminance() + 0.05;
      expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
    });
  }

  for (final (type, visibility, deposit, reviewed, paid, status, usage) in [
    ('private', trip, false, false, false, '정산 제외', '개인 지출 (정산 제외)'),
    ('private', private, false, false, false, '정산 제외', '개인 지출 (정산 제외)'),
    ('personal', private, false, false, false, '정산 제외', '개인 지출 (정산 제외)'),
    ('personal', trip, true, false, false, '정산 제외', '공금 입금 (정산 제외)'),
    ('common', trip, false, false, false, '정산 제외', '공금 지출 (정산 제외)'),
    ('personal', trip, false, false, false, '정산 전', '공동 지출 (정산 대상)'),
    ('personal', trip, false, false, true, '정산 완료', '공동 지출 (정산 대상)'),
    ('personal', trip, false, true, false, '이전 기록 검토', '공동 지출 (정산 대상)'),
  ]) {
    testWidgets(
      'local card $type $visibility deposit=$deposit reviewed=$reviewed $status',
      (tester) async {
        final expense = SettlementExpenseRow.fromJson(
          fixture.expense(3, 5),
        ).expense.copyWith(
          paymentType: type,
          visibility: visibility,
          isDeposit: deposit,
          currency: 'KRW',
          totalAmount: 12000,
          settlementStatus: paid ? 'settled' : 'unsettled',
        );
        final workspace = TripWorkspace(
          trip: Trip(
            id: expense.tripId,
            title: '여행',
            description: '',
            baseCurrency: 'KRW',
            startDate: '2026-07-01',
            endDate: '2026-07-03',
          ),
          members: const [],
          places: const [],
          schedules: const [],
          expenses: [expense],
          photos: const [],
          scheduleVotes: const [],
          shoppingItems: const [],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: ExpenseItemCard(
                expense: expense,
                workspace: workspace,
                userBaseCurrency: 'KRW',
                rates: const {},
                currencyLedgerLookupComplete: reviewed,
              ),
            ),
          ),
        );
        expect(find.text(status), findsOneWidget);
        expect(find.text(usage), findsOneWidget);
        expect(find.text('KRW 12,000'), findsOneWidget);
        expect(
          find.text(visibility == private ? '나만 보기' : '여행 멤버와 공유'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        _expectReadable(tester, status);
        _expectReadable(tester, usage);
        _expectReadable(tester, visibility == private ? '나만 보기' : '여행 멤버와 공유');
      },
    );
  }
}
