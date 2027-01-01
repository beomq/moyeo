import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';

/// 정산 용도는 행의 가시성과 독립된 축이다.
enum ExpenseUsage { shared, common, private }

extension ExpenseUsageX on ExpenseUsage {
  String get paymentType => switch (this) {
    ExpenseUsage.shared => 'personal',
    ExpenseUsage.common => 'common',
    ExpenseUsage.private => 'private',
  };

  String get databaseUsageType => switch (this) {
    ExpenseUsage.shared => 'shared',
    ExpenseUsage.common => 'shared',
    ExpenseUsage.private => 'private',
  };

  /// A public individual expense remains settlement-excluded without using
  /// the canonical private-row storage value.
  String databaseUsageTypeFor(ExpenseVisibility visibility) {
    if (visibility == ExpenseVisibility.trip && this == ExpenseUsage.private) {
      return 'individual';
    }
    return databaseUsageType;
  }

  String get label => switch (this) {
    ExpenseUsage.shared => '공동 지출 (정산 대상)',
    ExpenseUsage.common => '공금 지출 (정산 제외)',
    ExpenseUsage.private => '개인 지출 (정산 제외)',
  };

  String get description => switch (this) {
    ExpenseUsage.shared => '멤버와 나눠 정산할 지출이에요.',
    ExpenseUsage.common => '공금 예산에서 사용하며 개인 정산에는 포함되지 않아요.',
    ExpenseUsage.private => '개인 예산으로 기록하며 정산에는 포함되지 않아요.',
  };

  static ExpenseUsage fromPaymentType(String paymentType) {
    return switch (paymentType) {
      'common' => ExpenseUsage.common,
      'private' => ExpenseUsage.private,
      _ => ExpenseUsage.shared,
    };
  }
}

class ExpenseFormKey {
  const ExpenseFormKey({
    required this.tripId,
    required this.surface,
    this.expenseId,
    this.scheduleId,
  });

  final String tripId;
  final String surface;
  final String? expenseId;
  final String? scheduleId;

  @override
  bool operator ==(Object other) {
    return other is ExpenseFormKey &&
        other.tripId == tripId &&
        other.surface == surface &&
        other.expenseId == expenseId &&
        other.scheduleId == scheduleId;
  }

  @override
  int get hashCode => Object.hash(tripId, surface, expenseId, scheduleId);
}

/// 마지막으로 보낸 그대로. 답을 못 받고 다시 누를 때 환율이 그새 바뀌면 서버가 다른
/// 경비로 보고 두 번 적으므로, 보낸 것을 그대로 쓴다.
typedef SentExpense =
    ({String title, String amount, String currency, FxSnapshot? fx});

class ExpenseFormState {
  const ExpenseFormState({
    this.usage = ExpenseUsage.shared,
    this.visibility = ExpenseVisibility.trip,
    this.currency = '',
    this.expenseDate,
    this.splitMemberIds = const [],
    this.paidBy,
    this.reselectPayer = false,
    this.reselectBeneficiaries = false,
    this.unknownResult = false,
    this.editingExpense,
    this.isInitialized = false,
    this.currencySelectionTouched = false,
    this.isSaving = false,
    this.intent,
    this.sent,
    this.stored = false,
    this.saved = false,
    this.validationMessage,
  });

  final ExpenseUsage usage;
  final ExpenseVisibility visibility;
  final String currency;
  final String? expenseDate;
  final List<String> splitMemberIds;
  final String? paidBy;
  final bool reselectPayer;
  final bool reselectBeneficiaries;
  final bool unknownResult;
  final Expense? editingExpense;
  final bool isInitialized;
  final bool currencySelectionTouched;
  final bool isSaving;
  final ExpenseCommand? intent;
  final SentExpense? sent;

  /// 서버가 저장했다고 답했다. 목록을 다시 읽는 것은 아직일 수 있다.
  final bool stored;
  final bool saved;
  final String? validationMessage;

  String? get memberNotice {
    if (visibility != ExpenseVisibility.trip) return null;
    if (reselectPayer && reselectBeneficiaries) {
      return '멤버가 여행을 떠나 결제자와 정산 수혜자를 다시 선택해야 해요.';
    }
    if (reselectPayer) return '결제자가 여행을 떠나 새 결제자를 선택해야 해요.';
    if (reselectBeneficiaries) {
      return '수혜자가 여행을 떠나 정산 수혜자를 다시 선택해야 해요.';
    }
    return null;
  }

  String? get saveNotice {
    if (validationMessage != null &&
        validationMessage != ExpenseWriteError.unknown.message) {
      return validationMessage;
    }
    if (unknownResult && intent?.scalar == true) {
      final original = intent!.params;
      final ids = original['p_participant_ids'] as List;
      if (visibility != ExpenseVisibility.trip ||
          paidBy != original['p_paid_by'] ||
          ids.length != splitMemberIds.length ||
          !splitMemberIds.toSet().containsAll(ids)) {
        return '이전 저장 결과를 확인하지 못했어요. 변경한 내용은 새 경비로 등록되므로 중복 여부를 확인해 주세요.';
      }
    }
    return validationMessage;
  }

  bool get isSharedSettlement =>
      usage == ExpenseUsage.shared && visibility == ExpenseVisibility.trip;

  ExpenseFormState copyWith({
    ExpenseUsage? usage,
    ExpenseVisibility? visibility,
    String? currency,
    String? expenseDate,
    List<String>? splitMemberIds,
    Object? paidBy = _unset,
    bool? reselectPayer,
    bool? reselectBeneficiaries,
    bool? unknownResult,
    Object? editingExpense = _unset,
    bool? isInitialized,
    bool? currencySelectionTouched,
    bool? isSaving,
    ExpenseCommand? intent,
    SentExpense? sent,
    bool? stored,
    bool? saved,
    Object? validationMessage = _unset,
  }) {
    return ExpenseFormState(
      usage: usage ?? this.usage,
      visibility: visibility ?? this.visibility,
      currency: currency ?? this.currency,
      expenseDate: expenseDate ?? this.expenseDate,
      splitMemberIds: List.unmodifiable(splitMemberIds ?? this.splitMemberIds),
      paidBy: identical(paidBy, _unset) ? this.paidBy : paidBy as String?,
      reselectPayer: reselectPayer ?? this.reselectPayer,
      reselectBeneficiaries:
          reselectBeneficiaries ?? this.reselectBeneficiaries,
      unknownResult: unknownResult ?? this.unknownResult,
      editingExpense:
          identical(editingExpense, _unset)
              ? this.editingExpense
              : editingExpense as Expense?,
      isInitialized: isInitialized ?? this.isInitialized,
      currencySelectionTouched:
          currencySelectionTouched ?? this.currencySelectionTouched,
      isSaving: isSaving ?? this.isSaving,
      intent: intent ?? this.intent,
      sent: sent ?? this.sent,
      stored: stored ?? this.stored,
      saved: saved ?? this.saved,
      validationMessage:
          identical(validationMessage, _unset)
              ? this.validationMessage
              : validationMessage as String?,
    );
  }

  ExpenseFormState selectUsage(ExpenseUsage nextUsage) {
    return copyWith(
      usage: nextUsage,
      splitMemberIds: splitMemberIds,
      validationMessage: null,
    );
  }

  ExpenseFormState selectVisibility(ExpenseVisibility nextVisibility) {
    return copyWith(visibility: nextVisibility, validationMessage: null);
  }
}

const _unset = Object();

class ExpenseFormSubmission {
  const ExpenseFormSubmission({
    required this.title,
    required this.totalAmount,
    required this.fxRate,
    required this.currency,
    required this.expenseDate,
    required this.usage,
    required this.visibility,
  });

  final String title;
  final double totalAmount;
  final double fxRate;
  final String currency;
  final String expenseDate;
  final ExpenseUsage usage;
  final ExpenseVisibility visibility;
}
