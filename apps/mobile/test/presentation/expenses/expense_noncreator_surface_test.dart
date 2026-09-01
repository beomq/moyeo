import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/mappers/expense_mapper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_not_found_state.dart';

void main() {
  testWidgets(
    'Given B receives a sanitized workspace without A private row, when a deep link resolves, then only generic not-found copy renders',
    (tester) async {
      final sanitized = sanitizeTripWorkspaceForViewer(
        workspace: _workspaceWithAPrivateExpense,
        viewerId: 'viewer-b',
      );

      expect(sanitized.expenses, isEmpty);
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: const Scaffold(body: ExpenseNotFoundState()),
        ),
      );

      expect(find.text(genericExpenseNotFoundCopy), findsOneWidget);
      expect(find.text('redacted A-private body'), findsNothing);
      expect(find.text('viewer-a'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

const _workspaceWithAPrivateExpense = TripWorkspace(
  trip: Trip(
    id: 'trip-a',
    title: 'redacted trip',
    startDate: '2026-07-01',
    endDate: '2026-07-03',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [],
  places: [],
  schedules: [],
  expenses: [
    Expense(
      id: 'a-private',
      tripId: 'trip-a',
      title: 'redacted A-private body',
      totalAmount: 12000,
      currency: 'KRW',
      fxRate: 1,
      amountBase: 12000,
      paidBy: 'viewer-a',
      createdBy: 'viewer-a',
      visibility: ExpenseVisibility.private,
      splitType: 'unconfigured',
      expenseDate: '2026-07-01',
      note: '',
      payerType: 'individual',
      payMethod: 'cash',
      isDeposit: false,
      splitMembers: [],
      paymentType: 'private',
    ),
  ],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);
