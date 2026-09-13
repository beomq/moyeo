import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';

void main() {
  group('ExpenseFormState', () {
    test(
      'Given a public individual usage, when the state is read, then canonical visibility stays trip and no privacy is inferred',
      () {
        final state = const ExpenseFormState().selectUsage(
          ExpenseUsage.private,
        );

        expect(state.usage, ExpenseUsage.private);
        expect(state.visibility, ExpenseVisibility.trip);
        expect(state.usage.label, '개인 지출 (정산 제외)');
        expect(
          state.usage.databaseUsageTypeFor(state.visibility),
          'individual',
        );
      },
    );

    test(
      'Given shared split members, when private visibility is selected, then usage remains independently selected until submission validation',
      () {
        final state = const ExpenseFormState(
          splitMemberIds: ['viewer-a', 'viewer-b'],
        ).selectVisibility(ExpenseVisibility.private);

        expect(state.visibility, ExpenseVisibility.private);
        expect(state.usage, ExpenseUsage.shared);
        expect(state.splitMemberIds, ['viewer-a', 'viewer-b']);
      },
    );

    test('payer and beneficiaries remain independent immutable selections', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const key = ExpenseFormKey(tripId: 'trip-a', surface: 'standard');
      final controller = container.read(
        expenseFormViewModelProvider(key).notifier,
      );
      controller.initializeForCreate(
        currency: 'KRW',
        expenseDate: '2026-07-01',
        paidBy: 'payer-a',
        splitMemberIds: const ['beneficiary-b'],
      );
      final before = container.read(expenseFormViewModelProvider(key));

      controller.selectPayer('payer-c');
      controller.toggleSplitMember('beneficiary-d', true);
      final after = container.read(expenseFormViewModelProvider(key));

      expect(before.paidBy, 'payer-a');
      expect(before.splitMemberIds, const ['beneficiary-b']);
      expect(after.paidBy, 'payer-c');
      expect(after.splitMemberIds, const ['beneficiary-b', 'beneficiary-d']);
    });

    test(
      'a user-selected payment currency is not replaced by a late default',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        const key = ExpenseFormKey(tripId: 'trip-a', surface: 'standard');
        final controller = container.read(
          expenseFormViewModelProvider(key).notifier,
        );
        controller.initializeForCreate(
          currency: 'KRW',
          expenseDate: '2026-07-01',
        );

        expect(controller.applySuggestedCurrency('JPY'), isTrue);
        controller.selectCurrency('USD', baseCurrency: 'KRW');
        expect(controller.applySuggestedCurrency('EUR'), isFalse);
        expect(
          container.read(expenseFormViewModelProvider(key)).currency,
          'USD',
        );
      },
    );

    test(
      'Given a private visibility selection, when shared settlement is selected, then visibility remains independently selected',
      () {
        final state = const ExpenseFormState(
          usage: ExpenseUsage.private,
          visibility: ExpenseVisibility.private,
        ).selectUsage(ExpenseUsage.shared);

        expect(state.usage, ExpenseUsage.shared);
        expect(state.visibility, ExpenseVisibility.private);
      },
    );

    test(
      'Given private visibility with shared usage, when submitted, then the controller rejects the invalid private invariant without rewriting either selector',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        const key = ExpenseFormKey(tripId: 'trip-a', surface: 'standard');
        final controller = container.read(
          expenseFormViewModelProvider(key).notifier,
        );
        controller.initializeForCreate(
          currency: 'KRW',
          expenseDate: '2026-07-01',
        );
        controller.selectVisibility(ExpenseVisibility.private);

        final submission = controller.validate(
          title: 'redacted',
          amountText: '10000',
          fxRateText: '1',
        );
        final state = container.read(expenseFormViewModelProvider(key));

        expect(submission, isNull);
        expect(state.usage, ExpenseUsage.shared);
        expect(state.visibility, ExpenseVisibility.private);
        expect(state.validationMessage, '나만 보기는 개인 지출 (정산 제외)에서만 사용할 수 있습니다.');
      },
    );

    test(
      'Given an editable public individual row, when visibility changes and returns, then the controller keeps canonical visibility independent from usage',
      () {
        const expense = Expense(
          id: 'public-individual',
          tripId: 'trip-a',
          title: 'redacted',
          totalAmount: 10000,
          currency: 'KRW',
          fxRate: 1,
          amountBase: 10000,
          paidBy: 'viewer-a',
          createdBy: 'viewer-a',
          visibility: ExpenseVisibility.trip,
          splitType: 'unconfigured',
          expenseDate: '2026-07-01',
          note: '{"paymentType":"private"}',
          payerType: 'individual',
          payMethod: 'cash',
          isDeposit: false,
          splitMembers: [],
          paymentType: 'private',
        );

        final container = ProviderContainer();
        addTearDown(container.dispose);
        const key = ExpenseFormKey(
          tripId: 'trip-a',
          surface: 'standard',
          expenseId: 'public-individual',
        );
        final controller = container.read(
          expenseFormViewModelProvider(key).notifier,
        );

        controller.initializeForEdit(expense);
        var state = container.read(expenseFormViewModelProvider(key));

        expect(state.usage, ExpenseUsage.private);
        expect(state.visibility, ExpenseVisibility.trip);
        expect(state.editingExpense, expense);

        controller.selectVisibility(ExpenseVisibility.private);
        state = container.read(expenseFormViewModelProvider(key));
        expect(state.visibility, ExpenseVisibility.private);
        expect(state.usage, ExpenseUsage.private);

        controller.selectVisibility(ExpenseVisibility.trip);
        state = container.read(expenseFormViewModelProvider(key));
        expect(state.visibility, ExpenseVisibility.trip);
        expect(state.usage, ExpenseUsage.private);
      },
    );
  });
}
