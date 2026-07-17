import 'dart:convert';

import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';

String buildExpenseMemo({
  required ExpenseUsage usage,
  Expense? existingExpense,
  String? note,
}) {
  final fields = _decodeExistingMemo(existingExpense?.note);
  final isCommon = usage == ExpenseUsage.common;

  fields['payerType'] = isCommon ? 'shared' : 'individual';
  fields['payMethod'] = fields['payMethod'] ?? 'cash';
  fields['isDeposit'] = fields['isDeposit'] ?? false;
  fields['usageType'] = usage.databaseUsageType;
  fields['paymentType'] = usage.paymentType;
  fields['splitType'] = fields['splitType'] ?? 'unconfigured';
  fields['excludedMembers'] = fields['excludedMembers'] ?? <String>[];
  fields['splits'] = fields['splits'] ?? <String, double>{};
  fields['settledSplits'] = fields['settledSplits'] ?? <String, bool>{};
  if (note != null && note.trim().isNotEmpty) {
    fields['memo'] = note.trim();
  }

  return jsonEncode(fields);
}

String buildSettlementMemo({
  required Expense expense,
  required Map<String, bool> settledSplits,
}) {
  final fields = _decodeExistingMemo(expense.note);
  fields['memo'] = expense.note.startsWith('{') ? '' : expense.note;
  fields['payerType'] = expense.payerType;
  fields['payMethod'] = expense.payMethod;
  fields['isDeposit'] = expense.isDeposit;
  fields['usageType'] = ExpenseUsageX.fromPaymentType(
    expense.paymentType,
  ).databaseUsageType;
  fields['paymentType'] = expense.paymentType;
  fields['splitType'] = expense.splitType;
  fields['excludedMembers'] = expense.excludedMembers;
  fields['splits'] = expense.splits;
  fields['settledSplits'] = settledSplits;
  return jsonEncode(fields);
}

String buildSplitMemo({
  required Expense expense,
  required String splitType,
  required List<String> excludedMembers,
  required Map<String, double> splits,
}) {
  final fields = _decodeExistingMemo(expense.note);
  fields['memo'] = expense.note.startsWith('{') ? '' : expense.note;
  fields['payerType'] = expense.payerType;
  fields['payMethod'] = expense.payMethod;
  fields['isDeposit'] = expense.isDeposit;
  fields['usageType'] = ExpenseUsageX.fromPaymentType(
    expense.paymentType,
  ).databaseUsageType;
  fields['paymentType'] = expense.paymentType;
  fields['splitType'] = splitType;
  fields['excludedMembers'] = excludedMembers;
  fields['splits'] = splits;
  fields['settledSplits'] = expense.settledSplits;
  return jsonEncode(fields);
}

Map<String, dynamic> _decodeExistingMemo(String? note) {
  if (note == null || !note.startsWith('{') || !note.endsWith('}')) {
    return <String, dynamic>{};
  }
  try {
    final decoded = jsonDecode(note);
    return decoded is Map<String, dynamic>
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
  } on FormatException {
    return <String, dynamic>{};
  }
}
