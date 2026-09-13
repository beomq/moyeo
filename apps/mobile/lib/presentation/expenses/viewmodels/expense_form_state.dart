import 'package:moyeo/data/models/trip_models.dart';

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
    ExpenseUsage.shared => '동행인과 나눠 정산할 지출입니다.',
    ExpenseUsage.common => '공금 예산에서 사용하며 개인 정산에는 포함되지 않습니다.',
    ExpenseUsage.private => '개인 예산으로 기록하며 정산에는 포함되지 않습니다.',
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

class ExpenseFormState {
  const ExpenseFormState({
    this.usage = ExpenseUsage.shared,
    this.visibility = ExpenseVisibility.trip,
    this.currency = '',
    this.expenseDate,
    this.splitMemberIds = const [],
    this.paidBy,
    this.editingExpense,
    this.isInitialized = false,
    this.currencySelectionTouched = false,
    this.isSaving = false,
    this.validationMessage,
  });

  final ExpenseUsage usage;
  final ExpenseVisibility visibility;
  final String currency;
  final String? expenseDate;
  final List<String> splitMemberIds;
  final String? paidBy;
  final Expense? editingExpense;
  final bool isInitialized;
  final bool currencySelectionTouched;
  final bool isSaving;
  final String? validationMessage;

  bool get isSharedSettlement =>
      usage == ExpenseUsage.shared && visibility == ExpenseVisibility.trip;

  ExpenseFormState copyWith({
    ExpenseUsage? usage,
    ExpenseVisibility? visibility,
    String? currency,
    String? expenseDate,
    List<String>? splitMemberIds,
    Object? paidBy = _unset,
    Object? editingExpense = _unset,
    bool? isInitialized,
    bool? currencySelectionTouched,
    bool? isSaving,
    Object? validationMessage = _unset,
  }) {
    return ExpenseFormState(
      usage: usage ?? this.usage,
      visibility: visibility ?? this.visibility,
      currency: currency ?? this.currency,
      expenseDate: expenseDate ?? this.expenseDate,
      splitMemberIds: List.unmodifiable(splitMemberIds ?? this.splitMemberIds),
      paidBy: identical(paidBy, _unset) ? this.paidBy : paidBy as String?,
      editingExpense:
          identical(editingExpense, _unset)
              ? this.editingExpense
              : editingExpense as Expense?,
      isInitialized: isInitialized ?? this.isInitialized,
      currencySelectionTouched:
          currencySelectionTouched ?? this.currencySelectionTouched,
      isSaving: isSaving ?? this.isSaving,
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
