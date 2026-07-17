import 'dart:convert';

import 'package:moyeo/data/models/trip_models.dart';

Expense mapExpenseRow(Map<String, dynamic> row) {
  final createdBy = _requiredCreator(row['created_by']);
  final visibility = _parseVisibility(row['visibility']);
  final memo = row['memo'] as String? ?? '';
  final memoFields = _decodeMemo(memo);
  final participantRows =
      (row['expense_participants'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>();

  final memoSplits = _decodeSplits(memoFields['splits']);
  final memoSettledSplits = _decodeSettledSplits(memoFields['settledSplits']);

  final splitMembers =
      participantRows
          .map((participant) => participant['user_id'] as String)
          .toList();
  final splits =
      participantRows.isEmpty
          ? memoSplits
          : {
            for (final participant in participantRows)
              participant['user_id'] as String:
                  (participant['amount'] as num?)?.toDouble() ?? 0.0,
          };
  final settledSplits =
      participantRows.isEmpty
          ? memoSettledSplits
          : {
            for (final participant in participantRows)
              participant['user_id'] as String:
                  participant['is_settled'] as bool? ?? false,
          };

  return Expense(
    id: row['id'] as String,
    tripId: row['trip_id'] as String,
    scheduleId: row['schedule_id'] as String?,
    title: row['title'] as String,
    totalAmount: (row['total_amount'] as num).toDouble(),
    currency: row['currency'] as String,
    fxRate: (row['fx_rate'] as num).toDouble(),
    amountBase: (row['amount_base'] as num).toDouble(),
    paidBy: row['paid_by'] as String,
    createdBy: createdBy,
    visibility: visibility,
    splitType:
        _stringValue(memoFields['splitType']) ??
        row['split_type'] as String? ??
        'unconfigured',
    expenseDate: row['expense_date'] as String,
    note: memo,
    payerType: _stringValue(memoFields['payerType']) ?? 'individual',
    payMethod: _stringValue(memoFields['payMethod']) ?? 'card',
    isDeposit: _boolValue(memoFields['isDeposit']) ?? false,
    splitMembers: splitMembers,
    settlementStatus: row['settlement_status'] as String? ?? 'unsplit',
    paymentType:
        _normalizePaymentType(memoFields['paymentType']) ??
        _normalizePayerType(memoFields['payerType']) ??
        _normalizeUsageType(memoFields['usageType']) ??
        _normalizeUsageType(row['usage_type']) ??
        'personal',
    excludedMembers: _decodeStringList(memoFields['excludedMembers']),
    splits: splits,
    settledSplits: settledSplits,
  );
}

TripWorkspace sanitizeTripWorkspaceForViewer({
  required TripWorkspace workspace,
  required String viewerId,
}) {
  return workspace.copyWith(
    expenses:
        workspace.expenses
            .where(
              (expense) =>
                  expense.visibility == ExpenseVisibility.trip ||
                  expense.createdBy == viewerId,
            )
            .toList(),
  );
}

String _requiredCreator(Object? value) {
  return switch (value) {
    final String creator when creator.isNotEmpty => creator,
    _ => throw const FormatException('expense creator is required'),
  };
}

ExpenseVisibility _parseVisibility(Object? value) {
  return switch (value) {
    'trip' => ExpenseVisibility.trip,
    'private' => ExpenseVisibility.private,
    _ => throw const FormatException('expense visibility is invalid'),
  };
}

Map<String, dynamic> _decodeMemo(String memo) {
  if (!memo.startsWith('{') || !memo.endsWith('}')) {
    return const {};
  }

  try {
    final decoded = jsonDecode(memo);
    return decoded is Map<String, dynamic> ? decoded : const {};
  } on FormatException {
    return const {};
  }
}

String? _normalizePaymentType(Object? value) {
  return switch (value) {
    'personal' || 'shared' => 'personal',
    'common' => 'common',
    'private' => 'private',
    _ => null,
  };
}

String? _normalizePayerType(Object? value) {
  return value == 'shared' ? 'common' : null;
}

String? _normalizeUsageType(Object? value) {
  return value == 'individual' ? 'private' : _normalizePaymentType(value);
}

String? _stringValue(Object? value) => value is String ? value : null;

bool? _boolValue(Object? value) => value is bool ? value : null;

List<String> _decodeStringList(Object? value) {
  return switch (value) {
    final List<dynamic> values =>
      values.map((item) => item.toString()).toList(),
    _ => const [],
  };
}

Map<String, double> _decodeSplits(Object? value) {
  if (value is! Map) {
    return {};
  }

  return {
    for (final entry in value.entries)
      if (entry.value is num)
        entry.key.toString(): (entry.value as num).toDouble(),
  };
}

Map<String, bool> _decodeSettledSplits(Object? value) {
  if (value is! Map) {
    return {};
  }

  return {
    for (final entry in value.entries)
      entry.key.toString(): entry.value == true,
  };
}
