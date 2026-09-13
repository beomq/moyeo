import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';

class ExpenseFormViewModel
    extends AutoDisposeFamilyNotifier<ExpenseFormState, ExpenseFormKey> {
  @override
  ExpenseFormState build(ExpenseFormKey arg) => const ExpenseFormState();

  void initializeForCreate({
    required String currency,
    required String expenseDate,
    List<String> splitMemberIds = const [],
    String? paidBy,
  }) {
    if (state.isInitialized) return;
    state = state.copyWith(
      currency: currency,
      expenseDate: expenseDate,
      splitMemberIds: splitMemberIds,
      paidBy: paidBy,
      isInitialized: true,
    );
  }

  void initializeForEdit(Expense expense) {
    if (state.isInitialized) return;
    state = state.copyWith(
      usage: ExpenseUsageX.fromPaymentType(expense.paymentType),
      visibility: expense.visibility,
      currency: expense.currency,
      expenseDate: expense.expenseDate.substring(0, 10),
      splitMemberIds: expense.splitMembers,
      paidBy: expense.paidBy,
      editingExpense: expense,
      isInitialized: true,
    );
  }

  void selectUsage(ExpenseUsage usage) => state = state.selectUsage(usage);

  void selectVisibility(ExpenseVisibility visibility) =>
      state = state.selectVisibility(visibility);

  void selectCurrency(String currency, {required String baseCurrency}) {
    state = state.copyWith(
      currency: currency,
      currencySelectionTouched: true,
      validationMessage: null,
    );
  }

  bool applySuggestedCurrency(String currency) {
    if (!state.isInitialized ||
        state.editingExpense != null ||
        state.currencySelectionTouched ||
        state.currency == currency) {
      return false;
    }
    state = state.copyWith(currency: currency, validationMessage: null);
    return true;
  }

  void selectExpenseDate(String expenseDate) {
    state = state.copyWith(expenseDate: expenseDate, validationMessage: null);
  }

  void selectPayer(String memberId) {
    state = state.copyWith(paidBy: memberId, validationMessage: null);
  }

  void replaceSplitMemberIds(List<String> memberIds) {
    state = state.copyWith(
      splitMemberIds: List.unmodifiable(memberIds),
      validationMessage: null,
    );
  }

  void toggleSplitMember(String memberId, bool selected) {
    final next = [...state.splitMemberIds];
    if (selected) {
      if (!next.contains(memberId)) next.add(memberId);
    } else {
      next.remove(memberId);
    }
    replaceSplitMemberIds(next);
  }

  ExpenseFormSubmission? validate({
    required String title,
    required String amountText,
    required String fxRateText,
  }) {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) return _invalid('지출 내용을 입력해 주세요.');
    final amount = double.tryParse(amountText.trim());
    if (amount == null || amount <= 0) return _invalid('올바른 금액을 입력해 주세요.');
    final fxRate = double.tryParse(fxRateText.trim());
    if (fxRate == null || fxRate <= 0) return _invalid('올바른 환율을 입력해 주세요.');
    final expenseDate = state.expenseDate;
    if (state.currency.isEmpty || expenseDate == null) {
      return _invalid('통화와 결제 일자를 확인해 주세요.');
    }
    if (state.visibility == ExpenseVisibility.private &&
        state.usage != ExpenseUsage.private) {
      return _invalid('나만 보기는 개인 지출 (정산 제외)에서만 사용할 수 있습니다.');
    }
    if (state.visibility == ExpenseVisibility.private &&
        state.splitMemberIds.isNotEmpty) {
      return _invalid('나만 보기 경비에는 정산 참여자를 둘 수 없습니다.');
    }

    state = state.copyWith(validationMessage: null);
    return ExpenseFormSubmission(
      title: trimmedTitle,
      totalAmount: amount,
      fxRate: fxRate,
      currency: state.currency,
      expenseDate: expenseDate,
      usage: state.usage,
      visibility: state.visibility,
    );
  }

  void beginSaving() => state = state.copyWith(isSaving: true);

  void endSaving() => state = state.copyWith(isSaving: false);

  ExpenseFormSubmission? _invalid(String message) {
    state = state.copyWith(validationMessage: message);
    return null;
  }
}

final expenseFormViewModelProvider = NotifierProvider.autoDispose
    .family<ExpenseFormViewModel, ExpenseFormState, ExpenseFormKey>(
      ExpenseFormViewModel.new,
    );
