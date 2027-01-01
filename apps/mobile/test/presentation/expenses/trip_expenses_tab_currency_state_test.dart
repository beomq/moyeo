import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';

void main() {
  testWidgets(
    'expense tab survives async and nested currency failures without relabelling legacy rows',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(null),
            tripDashboardViewModelProvider.overrideWith(
              _StaticDashboardViewModel.new,
            ),
            currencyCatalogProvider.overrideWith(
              (ref) =>
                  Future<Result<List<CurrencyCatalogEntry>, Exception>>.error(
                    Exception('catalog transport'),
                  ),
            ),
            tripCurrencyLedgersProvider.overrideWith(
              (ref, tripId) =>
                  Future.value(Result.failure(Exception('ledger query'))),
            ),
            tripCurrencyDraftsProvider.overrideWith(
              (ref, tripId) =>
                  Future.value(Result.failure(Exception('draft query'))),
            ),
            tripCurrencySummaryProvider.overrideWith(
              (ref, tripId) =>
                  Future.value(Result.failure(Exception('summary query'))),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const Scaffold(body: TripExpensesTab(workspace: _workspace)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('경비 기록을 불러오지 못했어요.'), findsOneWidget);
      expect(find.text('정산 완료 (1)'), findsOneWidget);
      expect(find.text('정산 완료'), findsOneWidget);
      expect(find.text('이전 기록 검토'), findsNothing);
      expect(find.textContaining('내가 받을 돈'), findsNothing);
      expect(find.textContaining('내가 보낼 돈'), findsNothing);
    },
  );
}

class _StaticDashboardViewModel extends TripDashboardViewModel {
  @override
  TripDashboardState build(String arg) =>
      const TripDashboardState(userBaseCurrency: 'KRW');

  @override
  void initialize(TripWorkspace workspace) {}
}

const _expense = Expense(
  id: 'legacy-expense',
  tripId: 'trip-1',
  title: 'Legacy settled expense',
  totalAmount: 10000,
  currency: 'KRW',
  fxRate: 1,
  amountBase: 10000,
  paidBy: 'member-a',
  createdBy: 'member-a',
  visibility: ExpenseVisibility.trip,
  splitType: 'equal',
  expenseDate: '2026-09-12',
  note: '',
  payerType: 'individual',
  payMethod: 'cash',
  isDeposit: false,
  splitMembers: ['member-a'],
  settlementStatus: 'settled',
  paymentType: 'personal',
);

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-1',
    title: 'Trip',
    startDate: '2026-09-12',
    endDate: '2026-09-13',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'member-a', name: 'A', role: 'owner', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [_expense],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);
