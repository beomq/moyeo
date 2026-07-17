import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_list_viewmodel.dart';

void main() {
  test(
    'Given shared, public individual, and creator-private costs, when list, settle-all, and schedule totals are derived, then only shared settlement rows participate',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(
        expensesListViewModelProvider('trip-a').notifier,
      );
      final expenses = [
        _expense(id: 'shared-open', paymentType: 'personal'),
        _expense(
          id: 'public-individual',
          paymentType: 'private',
          visibility: ExpenseVisibility.trip,
        ),
        _expense(
          id: 'creator-private',
          paymentType: 'private',
          visibility: ExpenseVisibility.private,
        ),
        _expense(id: 'common', paymentType: 'common'),
        _expense(
          id: 'shared-settled',
          paymentType: 'personal',
          settlementStatus: 'settled',
        ),
      ];

      expect(
        controller.outstandingExpenses(expenses).map((expense) => expense.id),
        ['shared-open'],
      );
      controller.selectFilter(ExpensesListFilter.settled);
      expect(
        controller.visibleExpenses(expenses).map((expense) => expense.id),
        ['shared-settled'],
      );
      expect(calculateSettlementTotal(expenses), 20000);
    },
  );
}

Expense _expense({
  required String id,
  required String paymentType,
  ExpenseVisibility visibility = ExpenseVisibility.trip,
  String? settlementStatus,
}) {
  return Expense(
    id: id,
    tripId: 'trip-a',
    title: 'redacted',
    totalAmount: 10000,
    currency: 'KRW',
    fxRate: 1,
    amountBase: 10000,
    paidBy: 'viewer-a',
    createdBy: 'viewer-a',
    visibility: visibility,
    splitType: 'equal',
    expenseDate: '2026-07-01',
    note: '',
    payerType: 'individual',
    payMethod: 'cash',
    isDeposit: false,
    splitMembers: const ['viewer-a', 'viewer-b'],
    paymentType: paymentType,
    settlementStatus: settlementStatus,
  );
}
