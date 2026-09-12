import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_detail_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('legacy expense split editor ledger gate', () {
    testWidgets(
      'list blocks V2 and unknown-ledger entries but retains proven legacy editing',
      (tester) async {
        await _pumpCard(tester, ledger: _ledger, lookupComplete: true);
        expect(find.byIcon(Icons.edit_note), findsNothing);
        expect(find.byType(ExpenseSplitEditor), findsNothing);

        await _pumpCard(tester);
        expect(find.byIcon(Icons.edit_note), findsNothing);
        expect(find.byType(ExpenseSplitEditor), findsNothing);

        await _pumpCard(tester, lookupComplete: true);
        expect(find.byIcon(Icons.edit_note), findsOneWidget);
        await tester.tap(find.byIcon(Icons.edit_note));
        await tester.pump();
        expect(find.byType(ExpenseSplitEditor), findsOneWidget);
      },
    );

    testWidgets(
      'detail blocks V2 entry and ignores a stale inline-edit attempt',
      (tester) async {
        final container = await _pumpDetail(
          tester,
          ledgerResult: Future.value(Result.success([_ledger])),
          emptySplits: true,
        );

        expect(find.text('정산 인원/금액 세부 편집'), findsNothing);
        expect(find.text('배분 설정하기'), findsNothing);

        container
            .read(
              expenseDetailViewModelProvider(
                const ExpenseDetailKey(
                  tripId: 'trip-a',
                  expenseId: 'expense-a',
                ),
              ).notifier,
            )
            .setEditingSplit(true);
        await tester.pump();

        expect(find.byType(ExpenseSplitEditor), findsNothing);
      },
    );

    testWidgets(
      'detail blocks split entries while ledger identity is unavailable',
      (tester) async {
        final ledgerResult =
            Completer<Result<List<ExpenseCurrencyLedger>, Exception>>();
        await _pumpDetail(tester, ledgerResult: ledgerResult.future);

        expect(find.text('정산 인원/금액 세부 편집'), findsNothing);
        expect(find.text('배분 설정하기'), findsNothing);
        expect(find.byType(ExpenseSplitEditor), findsNothing);
      },
    );

    testWidgets('detail retains editing for a proven legacy expense', (
      tester,
    ) async {
      await _pumpDetail(
        tester,
        ledgerResult: Future.value(const Result.success([])),
      );

      final edit = find.text('정산 인원/금액 세부 편집');
      expect(edit, findsOneWidget);
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pump();

      expect(find.byType(ExpenseSplitEditor), findsOneWidget);
      expect(find.text('편집 취소'), findsOneWidget);
    });
  });
}

Future<void> _pumpCard(
  WidgetTester tester, {
  ExpenseCurrencyLedger? ledger,
  bool lookupComplete = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: ExpenseItemCard(
            expense: _expense,
            workspace: _workspace,
            userBaseCurrency: 'KRW',
            rates: const {},
            currencyLedger: ledger,
            currencyLedgerLookupComplete: lookupComplete,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<ProviderContainer> _pumpDetail(
  WidgetTester tester, {
  required Future<Result<List<ExpenseCurrencyLedger>, Exception>> ledgerResult,
  bool emptySplits = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() {
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(_creator),
        currentUserTripWorkspaceProvider.overrideWith(
          emptySplits
              ? _EmptySplitWorkspaceViewModel.new
              : _StaticWorkspaceViewModel.new,
        ),
        currencyCatalogProvider.overrideWith(
          (ref) => Future.value(const Result.success(<CurrencyCatalogEntry>[])),
        ),
        tripCurrencyLedgersProvider.overrideWith((ref, tripId) => ledgerResult),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: const ExpenseDetailScreen(
          tripId: 'trip-a',
          expenseId: 'expense-a',
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return ProviderScope.containerOf(
    tester.element(find.byType(ExpenseDetailScreen)),
  );
}

class _StaticWorkspaceViewModel extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);
}

class _EmptySplitWorkspaceViewModel extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      TripWorkspaceState.success(_emptySplitWorkspace);
}

final _ledger = ExpenseCurrencyLedger(
  expenseId: 'expense-a',
  tripId: 'trip-a',
  originalAmountMinor: BigInt.from(12000),
  originalCurrency: 'KRW',
  baseAmountMinor: BigInt.from(12000),
  baseCurrency: 'KRW',
  fx: FxSnapshot.sameCurrency(),
  confirmedBy: 'creator-a',
  confirmedAt: DateTime.utc(2026, 9, 12),
);

const _expense = Expense(
  id: 'expense-a',
  tripId: 'trip-a',
  title: 'Shared expense',
  totalAmount: 12000,
  currency: 'KRW',
  fxRate: 1,
  amountBase: 12000,
  paidBy: 'creator-a',
  createdBy: 'creator-a',
  visibility: ExpenseVisibility.trip,
  splitType: 'equal',
  expenseDate: '2026-09-12',
  note: '',
  payerType: 'individual',
  payMethod: 'cash',
  isDeposit: false,
  splitMembers: ['creator-a', 'member-b'],
  settlementStatus: 'unsplit',
  paymentType: 'personal',
);

final _emptySplitWorkspace = _workspace.copyWith(
  expenses: [
    _expense.copyWith(excludedMembers: const ['creator-a', 'member-b']),
  ],
);

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-a',
    title: 'Trip',
    startDate: '2026-09-12',
    endDate: '2026-09-13',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(
      id: 'creator-a',
      name: 'Creator',
      role: 'owner',
      status: 'accepted',
    ),
    TripMember(
      id: 'member-b',
      name: 'Member',
      role: 'editor',
      status: 'accepted',
    ),
  ],
  places: [],
  schedules: [],
  expenses: [_expense],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

const _creator = User(
  id: 'creator-a',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-09-12T00:00:00Z',
);
