import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';

import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'expense_submission.dart';
import 'expenses_viewmodel.dart';

class ExpenseFormViewModel
    extends AutoDisposeFamilyNotifier<ExpenseFormState, ExpenseFormKey> {
  UnconfirmedPrivateCreate? _unconfirmed;

  /// 답을 못 받은 경비가 있으면 창을 닫아도 붙들어 둔다. 놓으면 다시 열어 같은 것을
  /// 적을 때 서버가 새 경비로 본다.
  KeepAliveLink? _unanswered;

  @override
  ExpenseFormState build(ExpenseFormKey arg) {
    final viewer = ref.watch(expenseFormViewerProvider);
    if (arg.expenseId == null &&
        viewer != null &&
        ref.watch(expenseBackendProvider)) {
      ref.listen(expenseAccessProvider(arg.tripId), (_, access) {
        if (access != null && access.viewer == viewer && access.read.current) {
          _reconcileMembers(access);
        }
      });
    }
    _unconfirmed = null;
    _unanswered = null;
    return const ExpenseFormState();
  }

  /// 답을 못 받은 경비를 놓고 새로 적는다.
  void startOver() {
    _release();
    _unconfirmed = null;
    state = const ExpenseFormState();
  }

  void _release() {
    _unanswered?.close();
    _unanswered = null;
  }

  /// 금액을 적기 시작했으면 통화는 사람만 바꾼다. 늦게 온 목적지 통화가 바꾸면 적은
  /// 1,000원이 1,000달러가 된다.
  void keepCurrency() {
    if (!state.currencySelectionTouched) {
      state = state.copyWith(currencySelectionTouched: true);
    }
  }

  void _reconcileMembers(ExpenseAccess access) {
    if (!state.isInitialized || state.saved || state.editingExpense != null) {
      return;
    }
    final valid = access.members.containsKey;
    final lostPayer = state.paidBy != null && !valid(state.paidBy);
    final remaining = state.splitMemberIds.where(valid).toList();
    final lostShare = remaining.length != state.splitMemberIds.length;
    if (!lostPayer && !lostShare) return;
    // Never edit the submitted command, even if its reply is still pending.
    state = state.copyWith(
      paidBy: lostPayer ? null : state.paidBy,
      splitMemberIds: remaining,
      reselectPayer: state.reselectPayer || lostPayer,
      reselectBeneficiaries: state.reselectBeneficiaries || lostShare,
    );
  }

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
    if (ref.read(expenseBackendProvider)) {
      final access = ref.read(expenseAccessProvider(arg.tripId));
      if (access != null && access.read.current) _reconcileMembers(access);
    }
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
    if (state.isSaving ||
        state.intent != null ||
        !state.isInitialized ||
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
    if (!_selectable(memberId)) return;
    state = state.copyWith(
      paidBy: memberId,
      reselectPayer: false,
      validationMessage: null,
    );
  }

  bool _selectable(String id) =>
      !ref.read(expenseBackendProvider) ||
      ref.read(expenseAccessProvider(arg.tripId))?.members.containsKey(id) ==
          true;

  void replaceSplitMemberIds(List<String> memberIds) {
    state = state.copyWith(
      splitMemberIds: List.unmodifiable(memberIds),
      validationMessage: null,
    );
  }

  void toggleSplitMember(String memberId, bool selected) {
    if (!_selectable(memberId) ||
        state.splitMemberIds.contains(memberId) == selected) {
      return;
    }
    final next = [...state.splitMemberIds];
    if (selected) {
      next.add(memberId);
    } else {
      next.remove(memberId);
    }
    state = state.copyWith(
      splitMemberIds: next,
      reselectBeneficiaries: next.isEmpty && state.reselectBeneficiaries,
      validationMessage: null,
    );
  }

  /// 나눌 사람이 여행을 떠났을 때 남은 사람끼리 나누기로 한다.
  void keepRemainingSharers() {
    if (state.splitMemberIds.isEmpty) return;
    state = state.copyWith(
      reselectBeneficiaries: false,
      validationMessage: null,
    );
  }

  void showValidation(String message) =>
      state = state.copyWith(validationMessage: message);

  String? validate({
    required String title,
    required String amountText,
    required String fxRateText,
  }) {
    final trimmedTitle = title.trim();
    if (state.memberNotice case final message?) return _invalid(message);
    if (trimmedTitle.isEmpty) return _invalid('지출 내용을 입력해 주세요.');
    if (amountText.trim().isEmpty) return _invalid('올바른 금액을 입력해 주세요.');
    if (state.visibility == ExpenseVisibility.private &&
        fxRateText.trim().isEmpty) {
      return _invalid('이 경비에는 양수 환율이 필요해요.');
    }
    final expenseDate = state.expenseDate;
    if (state.currency.isEmpty || expenseDate == null) {
      return _invalid('통화와 결제 일자를 확인해 주세요.');
    }
    if (state.visibility == ExpenseVisibility.private &&
        state.usage != ExpenseUsage.private) {
      return _invalid('나만 보기는 개인 지출 (정산 제외)에서만 사용할 수 있어요.');
    }
    if (state.visibility == ExpenseVisibility.private &&
        state.splitMemberIds.isNotEmpty) {
      return _invalid('나만 보기 경비에는 정산 참여자를 둘 수 없어요.');
    }

    state = state.copyWith(validationMessage: null);
    return trimmedTitle;
  }

  Future<ExpenseSave?> submit({
    required ExpenseAccess access,
    required String title,
    required String amount,
    required String rate,
    required String note,
    FxSnapshot? reference,
    ExpenseDecimals? decimals,
    bool review = false,
  }) async {
    if (state.isSaving || state.saved) return null;
    if (access.tripId != arg.tripId ||
        access.viewer != ref.read(expenseFormViewerProvider) ||
        !identical(access, ref.read(expenseAccessProvider(arg.tripId)))) {
      throw ExpenseWriteError.denied;
    }
    if (validate(title: title, amountText: amount, fxRateText: rate) == null) {
      throw FormatException(state.validationMessage ?? '입력값을 확인해 주세요.');
    }
    final next = expenseSubmission(
      access: access,
      key: arg,
      form: state,
      title: title,
      amount: amount,
      rate: rate,
      note: note,
      reference: reference,
      decimals: decimals,
      review: review,
    );
    final prior = state.intent;
    final retry = _unconfirmed;
    final replay =
        retry != null &&
        retry.viewer == access.viewer &&
        retry.command.samePrivateCreateInput(next);
    if (!replay) _unconfirmed = null;
    final command =
        prior != null && !prior.isPrivateCreate && prior.sameIntent(next)
            ? prior
            : next;
    state = state.copyWith(
      isSaving: true,
      unknownResult: false,
      intent: replay ? retry.command : command,
      sent: (
        title: title.trim(),
        amount: amount.trim(),
        currency: state.currency,
        fx: reference,
      ),
    );
    var active = true;
    ref.onDispose(() => active = false);
    try {
      final result = await ref
          .read(expensesViewModelProvider(arg.tripId).notifier)
          .submit(
            access,
            command,
            retry: replay ? retry : null,
            onUnknown: (pending) {
              if (active) _unconfirmed = pending;
            },
            onStored: () {
              if (active) state = state.copyWith(stored: true);
            },
          );
      if (active) {
        _unconfirmed = null;
        _release();
        state = state.copyWith(saved: true);
      }
      return result;
    } on ExpenseWriteError catch (error) {
      if (active && error == ExpenseWriteError.unknown) {
        // 짧은 창만 다시 열 때 적던 것을 되살린다.
        if (arg.surface == 'quick') _unanswered ??= ref.keepAlive();
        state = state.copyWith(unknownResult: true);
      } else if (active) {
        _release();
      }
      if (active && error == ExpenseWriteError.stale) _unconfirmed = null;
      rethrow;
    } finally {
      if (active) state = state.copyWith(isSaving: false);
    }
  }

  String? _invalid(String message) {
    state = state.copyWith(validationMessage: message);
    return null;
  }
}

final expenseFormViewModelProvider = NotifierProvider.autoDispose
    .family<ExpenseFormViewModel, ExpenseFormState, ExpenseFormKey>(
      ExpenseFormViewModel.new,
    );
