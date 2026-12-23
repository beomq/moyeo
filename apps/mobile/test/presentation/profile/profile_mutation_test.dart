import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_expense_plan.dart';

import 'profile_mutation_fixture.dart';
import 'profile_projection_fixture.dart';

const _catalog = [
  CurrencyCatalogEntry(code: 'KRW', exponent: 0, active: true),
  CurrencyCatalogEntry(code: 'USD', exponent: 2, active: true),
];

const _current = Expense(
  id: expense, tripId: trip, title: '식사', totalAmount: 125, currency: 'KRW',
  fxRate: 1, amountBase: 125, paidBy: me, createdBy: me,
  visibility: ExpenseVisibility.trip, splitType: 'equal', expenseDate: date,
  note: '', payerType: 'individual', payMethod: 'cash', isDeposit: false,
  splitMembers: [me], splits: {me: 125},
);

GlobalCurrencyExpensePlan _plan(String currency) =>
    GlobalCurrencyExpensePlan.build(
      catalog: _catalog, title: '식사', amountText: '150',
      originalCurrency: currency, baseCurrency: 'KRW', rateText: '',
      paidBy: me, participantIds: [me],
    );

void main() {
  for (final entry in <String, List<Map<String, String>>?>{
    'empty 204': null,
    'revoked access zero rows': [],
    'missing id': [{}],
    'wrong id': [{'id': uuid(6)}],
    'multiple ids': [{'id': expense}, {'id': uuid(6)}],
  }.entries) {
    test('unconfirmed delete: ${entry.key} cannot refresh or report success', () async {
      final h = MutationFixture()
        ..deleteRows = entry.value
        ..subscribe();
      await h.flush();
      final result = h.actions.deleteExpense(expense);
      await h.deleteStarted.future.timeout(const Duration(seconds: 2));
      h.allowDelete.complete(true);
      expect(await result, isA<Failure>());
      await h.flush();
      expect(h.requestedDeletedId, isTrue);
      expect(h.refresh.started.isCompleted, isFalse);
      expect(h.amount, 125);
      expect(h.totals, [125]);
      expect((h.profiles, h.pages), (1, 1));
    });
  }

  test('active stats: delayed delete commits 125 → 0 before failed refresh', () async {
    final h = MutationFixture()..subscribe();
    await h.flush();
    expect(h.totals, [125]);
    final refresh = Completer<Result<TripWorkspace, Exception>>();
    h.refresh.pending = refresh;
    final result = h.actions.deleteExpense(expense);
    await h.deleteStarted.future.timeout(const Duration(seconds: 2));
    await h.flush();
    expect(h.requestedDeletedId, isTrue);
    expect(h.pages, 1);
    h.allowDelete.complete(true);
    await h.refresh.started.future.timeout(const Duration(seconds: 2));
    await h.flush();
    expect(h.totals, [125, 0]);
    expect(h.amount, 0);
    refresh.complete(Result.failure(Exception('workspace failed')));
    expect(await result, isA<Success>());
    await h.flush();
    expect((h.profiles, h.pages), (2, 2));
  });

  test('hidden delete does not fetch until reopening', () async {
    final h = MutationFixture();
    final sub = h.subscribe();
    await h.flush();
    sub.close();
    h.allowDelete.complete(true);
    expect(await h.actions.deleteExpense(expense), isA<Success>());
    await h.flush();
    expect((h.profiles, h.pages), (1, 1));
    h.subscribe();
    await h.flush();
    expect(h.totals, [125, 0]);
    expect((h.profiles, h.pages), (2, 2));
  });

  test('denied delete and pure receipt keep gross spending cached', () async {
    final h = MutationFixture()..subscribe();
    await h.flush();
    h.allowDelete.complete(false);
    final denial = await h.actions.deleteExpense(expense);
    expect(denial, isA<Failure>());
    expect(denial.whenOrNull(failure: (e) => e.toString()), isNot(contains('denied')));
    expect(h.refresh.started.isCompleted, isFalse);
    await h.flush();
    expect(h.pages, 1);
    expect(await h.actions.toggleSettlement(
      expenseId: expense, memberId: me, settled: true, memo: '{}',
      settlementStatus: 'settled',
    ), isA<Success>());
    await h.flush();
    final retired = await h.actions.settleAllExpenses(expenseIds: [expense]);
    expect(retired.whenOrNull(failure: (e) => e), same(ExpenseWriteError.denied));
    await h.flush();
    expect(h.totals, [125]);
    expect((h.profiles, h.pages), (1, 1));
  });

  test('old delete completion cannot reload the new A in A-B-A', () async {
    final h = MutationFixture()..subscribe();
    await h.flush();
    final pending = h.actions.deleteExpense(expense);
    await h.deleteStarted.future.timeout(const Duration(seconds: 2));
    final viewer = h.container.read(identity.notifier);
    h.amount = 42;
    viewer.state = WorkspaceViewerIdentity(userId: uuid(8), generation: 2);
    await h.flush();
    h.amount = 98;
    viewer.state = const WorkspaceViewerIdentity(userId: me, generation: 3);
    await h.flush();
    h.allowDelete.complete(true);
    expect(await pending, isA<Success>());
    await h.flush();
    expect(h.totals, [125, 42, 98]);
    expect((h.profiles, h.pages), (3, 3));
  });

  test('private create, schedule create and edit each refresh active stats once', () async {
    final h = MutationFixture()..amount = 0;
    h.subscribe();
    await h.flush();
    expect(await h.actions.createExpense(
      scheduleId: null, title: '식사', totalAmount: 125, currency: 'KRW',
      fxRate: 1, expenseDate: date, usage: ExpenseUsage.private,
      visibility: ExpenseVisibility.private,
    ), isA<Success>());
    await h.flush();
    expect(await h.actions.updateExpense(
      expenseId: expense, currentExpense: _current, title: '식사',
      totalAmount: 200, currency: 'KRW', fxRate: 1, expenseDate: date,
      usage: ExpenseUsage.private, visibility: ExpenseVisibility.trip,
    ), isA<Success>());
    await h.flush();
    expect(await h.actions.createScheduleExpense(
      scheduleId: uuid(9), note: '', splitMemberIds: const [],
      submission: const ExpenseFormSubmission(
        title: '식사', totalAmount: 30, currency: 'KRW', fxRate: 1,
        expenseDate: date, usage: ExpenseUsage.private,
        visibility: ExpenseVisibility.private,
      ),
    ), isA<Success>());
    await h.flush();
    expect(h.totals, [0, 125, 200, 230]);
    expect((h.profiles, h.pages), (4, 4));
  });

  test('confirmed v2 creation, edit and changed split reload exactly once each', () async {
    final h = MutationFixture()..amount = 0;
    h.subscribe();
    await h.flush();
    expect(await h.actions.createPublicExpenseV2(
      plan: _plan('KRW'), scheduleId: null, expenseDate: date,
      usage: ExpenseUsage.shared,
    ), isA<Success>());
    await h.flush();
    expect(await h.actions.updatePublicExpenseV2(
      expenseId: expense, currentExpense: _current.copyWith(totalAmount: 150, amountBase: 150),
      ledger: ExpenseCurrencyLedger(
        expenseId: expense, tripId: trip, originalAmountMinor: BigInt.from(150),
        originalCurrency: 'KRW', baseAmountMinor: BigInt.from(150),
        baseCurrency: 'KRW', fx: FxSnapshot.sameCurrency(), confirmedBy: null,
        confirmedAt: DateTime.utc(2026),
      ),
      plan: GlobalCurrencyExpensePlan.build(
        catalog: _catalog, title: '식사', amountText: '180',
        originalCurrency: 'KRW', baseCurrency: 'KRW', rateText: '',
        paidBy: me, participantIds: [me],
      ),
    ), isA<Success>());
    await h.flush();
    expect(await h.actions.saveExpenseSplits(
      expenseId: expense, splitMode: 'custom', memo: '{}',
      finalSplits: {me: 75, uuid(5): 105}, excludedMembers: [],
      settledSplits: {},
    ), isA<Success>());
    await h.flush();
    expect(h.totals, [0, 150, 180, 75]);
    expect((h.profiles, h.pages), (4, 4));
  });

  test('draft save is invisible and finalization reloads gross once', () async {
    final h = MutationFixture()..amount = 0;
    h.subscribe();
    await h.flush();
    expect(await h.actions.createPublicExpenseV2(
      plan: _plan('USD'), scheduleId: null, expenseDate: date,
      usage: ExpenseUsage.shared,
    ), isA<Success>());
    await h.flush();
    expect(h.pages, 1);
    final provider = globalCurrencyActionsProvider(trip);
    h.container.listen(provider, (_, __) {});
    final actions = h.container.read(provider.notifier);
    actions.beginFinalizeDraft(ExpenseCurrencyDraft(
      id: uuid(4), tripId: trip, scheduleId: null, placeId: null, title: '식사',
      originalAmountMinor: BigInt.from(15000), originalCurrency: 'USD',
      paidBy: me, expenseDate: date, memo: null, usageType: ExpenseUsageType.shared,
      participantIds: [me], createdBy: me, idempotencyKey: 'fixture',
      createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026),
    ), 'KRW');
    actions.setFinalizeRate('1300');
    expect(await actions.finalizeDraft(catalog: _catalog, baseCurrency: 'KRW'),
        isA<Success>());
    await h.flush();
    expect(h.totals, [0, 195000]);
    expect((h.profiles, h.pages), (2, 2));
  });
}
