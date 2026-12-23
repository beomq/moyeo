import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

/// A cold home or schedule tab does not request expenses. The existing
/// explicit section read loads all pages and publishes its completion first.
final publicExpenseTotalsProvider = Provider.autoDispose
    .family<PublicExpenseTotals?, String>((ref, tripId) {
      final viewer = ref.watch(expenseFormViewerProvider);
      if (viewer == null ||
          viewer.userId != ref.watch(currentUserProvider)?.id ||
          !ref
              .watch(workspaceReadStatusProvider(tripId))
              .canWrite(WorkspaceSection.expenses) ||
          !ref.exists(settlementProvider(tripId))) {
        return null;
      }
      final access = ref.watch(expenseAccessProvider(tripId));
      final read = access?.read;
      if (read == null ||
          !read.current ||
          !read.complete ||
          !read.snapshot.complete ||
          read.projection?.sharedTotalMinor == null) {
        return null;
      }
      final totals = PublicExpenseTotals._(read);
      for (final row in read.rows) {
        final e = row.expense;
        if (e.visibility != ExpenseVisibility.trip) continue;
        final ledger = row.ledger;
        if (ledger == null ||
            ledger.originalCurrency != e.currency ||
            ledger.fx.kind == FxKind.legacyUnknown) {
          return null;
        }
        switch (_publicUse(row)) {
          case null:
            return null;
          case _PublicUse.pending:
            continue;
          case _PublicUse.deposit:
            totals._deposits += ledger.baseAmountMinor;
            continue;
          case _PublicUse.spending:
            break;
        }
        if (e.paymentType == 'common') totals._spent += ledger.baseAmountMinor;
        final id = e.scheduleId;
        if (id == null) continue;
        (totals._rows[id] ??= []).add(row);
        totals._base.update(
          id,
          (v) => v + ledger.baseAmountMinor,
          ifAbsent: () => ledger.baseAmountMinor,
        );
        (totals._original[id] ??= {}).update(
          e.currency,
          (v) => v + ledger.originalAmountMinor,
          ifAbsent: () => ledger.originalAmountMinor,
        );
      }
      return totals;
    });

enum _PublicUse { spending, pending, deposit }

// The server's deposit guard accepts booleans and their case-insensitive
// text forms. The compatibility model alone maps string "true" to false.
bool? _marker(Map<String, dynamic> memo, String key) {
  if (!memo.containsKey(key)) return false;
  final value = memo[key];
  return switch (value is String ? value.toLowerCase() : value) {
    true || 'true' => true,
    false || 'false' => false,
    _ => null,
  };
}

_PublicUse? _publicUse(SettlementExpenseRow row) {
  final note = row.expense.note;
  if (!note.trimLeft().startsWith('{')) return _PublicUse.spending;
  final Object? memo;
  try {
    memo = jsonDecode(note);
  } on FormatException {
    return null;
  }
  if (memo is! Map<String, dynamic>) return null;
  final deposit = _marker(memo, 'isDeposit');
  final request = _marker(memo, 'isRequest');
  if (deposit == null || request == null) return null;
  if (!request && memo.containsKey('requestStatus')) return null;
  if (!deposit) return request ? null : _PublicUse.spending;

  // Metadata cannot reclassify confirmed obligations or a receipt as cash.
  if (row.isShared ||
      row.settlementKind != SettlementKind.notRequired ||
      row.serverReceiptGrant) {
    return null;
  }
  if (!request) return _PublicUse.deposit;
  return switch (memo['requestStatus']) {
    null || 'pending' || 'sent' => _PublicUse.pending,
    'completed' => _PublicUse.deposit,
    _ => null,
  };
}

class PublicExpenseTotals {
  PublicExpenseTotals._(this._read);
  final SettlementRead _read;
  final _rows = <String, List<SettlementExpenseRow>>{};
  final _base = <String, BigInt>{};
  final _original = <String, Map<String, BigInt>>{};
  BigInt _spent = BigInt.zero, _deposits = BigInt.zero;
  BigInt get spent => _spent;
  BigInt get deposits => _deposits;
  String base(BigInt value) => formatMinorAmount(
    value,
    _read.snapshot.baseCurrency,
    _read.snapshot.exponent!,
  );
  List<SettlementExpenseRow> rows(String schedule) =>
      _rows[schedule] ?? const [];
  String scheduleBase(String schedule) => base(_base[schedule] ?? BigInt.zero);
  String? principal(String schedule) => _original[schedule]?.entries
      .map(
        (e) =>
            formatMinorAmount(e.value, e.key, _read.catalog[e.key]!.exponent),
      )
      .join(' + ');
  String amount(SettlementExpenseRow row) {
    final ledger = row.ledger!;
    final exponent = _read.catalog[ledger.originalCurrency]!.exponent;
    final original = formatMinorAmount(
      ledger.originalAmountMinor,
      ledger.originalCurrency,
      exponent,
    );
    if (ledger.baseCurrency != 'KRW' ||
        _read.snapshot.exponent != 0 ||
        ledger.originalCurrency == 'KRW') {
      return original;
    }
    final reference = ApproximateCurrencyDisplay.fromWonSnapshot(
      originalAmountMinor: ledger.originalAmountMinor,
      originalExponent: exponent,
      fx: ledger.fx,
    );
    return reference.isAvailable ? '$original\n${reference.label}' : original;
  }
}
