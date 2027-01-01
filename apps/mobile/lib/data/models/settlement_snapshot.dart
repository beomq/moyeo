import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/mappers/expense_mapper.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';

part 'settlement_batch.dart';
part 'settlement_wire.dart';

/// Gross contributions are historical; net is the signed outstanding balance.
typedef SettlementBalance =
    ({String userId, BigInt paidMinor, BigInt owedMinor, BigInt netMinor});

/// Whole-trip result. Never substitute a page of expenses for these totals.
final class SettlementSnapshot {
  SettlementSnapshot.fromJson(Map<String, dynamic> json)
    : revision = _unsigned(json['revision']),
      viewerRevision = _unsigned(json['viewer_revision']),
      baseCurrency = _text(json['base_currency']),
      exponent = json['exponent'] == null ? null : _count(json['exponent']),
      publicCount = _count(json['public_count']),
      visibleCount = _count(json['visible_count']),
      ledgerCount = _count(json['ledger_count']),
      confirmedTotalMinor = _unsigned(json['confirmed_total_minor']),
      sharedTotalMinor = _unsigned(json['shared_total_minor']),
      complete = _flag(json['complete']),
      reasons = List.unmodifiable(_list(json['reasons']).map(_text)),
      balances = List.unmodifiable(_list(json['balances']).map(_balance)),
      _history = _freeze(
        json.containsKey('batch_history') ? json['batch_history'] : const [],
      ),
      _pending = _freeze(json['pending']),
      _start = _freeze(json['start']),
      knowsLeavers = json.containsKey('start'),
      activeBatch = switch (_freeze(json['active_batch'])) {
        null when json.containsKey('active_batch') => null,
        final Map<String, dynamic> batch => batch,
        _ => throw const FormatException('Invalid active_batch'),
      };

  final BigInt revision;
  final BigInt viewerRevision;
  final String baseCurrency;
  final int? exponent;
  final int publicCount;
  final int visibleCount;
  final int ledgerCount;
  final BigInt confirmedTotalMinor;
  final BigInt sharedTotalMinor;
  final bool complete;
  final List<String> reasons;
  final List<SettlementBalance> balances;
  final Map<String, dynamic>? activeBatch;
  final Object? _history;
  final Object? _pending;
  final Object? _start;

  /// 서버가 떠난 사람을 빼고 정산할 줄 안다.
  final bool knowsLeavers;

  // Older readers use only the presence of activeBatch to prevent rematching.
  // Decode the frozen M06 payload once, only for consumers of the typed view.
  late final SettlementBatch? batch = _currentBatch(this);
  late final List<SettlementBatch> batchHistory = _batchHistory(
    _history,
    batch,
  );
  late final SettlementStart? start =
      _start == null ? null : SettlementStart._(_object(_start));
  late final SettlementPending? pending =
      _pending == null ? null : SettlementPending._(_object(_pending));

  bool get hasValidCurrency => _currency.hasMatch(baseCurrency);

  bool get hasValidParties => balances.every((b) => _uuid.hasMatch(b.userId));

  static SettlementBalance _balance(Object? value) {
    final row = _object(value);
    return (
      userId: _text(row['user_id']),
      paidMinor: _unsigned(row['paid_minor']),
      owedMinor: _unsigned(row['owed_minor']),
      netMinor: _integer(row['net_minor']),
    );
  }
}

enum SettlementKind { open, direct, batch, review, notRequired }

/// A missing participant minor is different from a confirmed zero share.
typedef SettlementShare =
    ({String userId, BigInt? amountMinor, bool isSettled, DateTime? settledAt});

/// Shared detail/page parser. Expense remains the compatibility/display model;
/// its floating amounts and memo splits are never a source of minor units.
final class SettlementExpenseRow {
  SettlementExpenseRow.fromJson(Map<String, dynamic> json)
    : usageType = _text(json['usage_type']),
      legacyClosed = _optionalFlag(json, 'legacy_closed'),
      batchId = _optionalId(json['batch_id']),
      waiting = _optionalFlag(json, 'waiting'),
      ledger = _ledger(json),
      shares = List.unmodifiable(_list(json['shares']).map(_share)),
      settlementKind = switch (json['settlement_kind']) {
        'open' => SettlementKind.open,
        'direct' => SettlementKind.direct,
        'batch' => SettlementKind.batch,
        'review' => SettlementKind.review,
        'not_required' => SettlementKind.notRequired,
        _ => throw const FormatException('Invalid settlement_kind'),
      },
      _original = _number(json['total_amount']),
      _base = _number(json['amount_base']),
      serverReceiptGrant = _flag(json['can_confirm_direct_receipt']) {
    final issues = _list(json['reasons'] ?? const []).map(_text).toSet();
    final locked = legacyClosed || batchId != null;
    if ((legacyClosed && batchId != null) ||
        (waiting && settlementKind != SettlementKind.open) ||
        (locked &&
            settlementKind != SettlementKind.batch &&
            settlementKind != SettlementKind.review) ||
        ((waiting || locked) && serverReceiptGrant)) {
      // A lone ambiguous_status would offer the historical closure review.
      issues.addAll(['ambiguous_status', 'batch_source_mismatch']);
    }
    participants = _checkParticipants(json, shares, ledger, issues);
    if (json['reasons'] == null) issues.add('incomplete');
    expense = mapExpenseRow(json);
    privatePurchase = _purchase(json['private_purchase']);
    if (expense.id.trim().isEmpty || expense.paidBy.trim().isEmpty) {
      issues.add('invalid_id');
    }
    if (!const {'shared', 'individual', 'private'}.contains(usageType)) {
      issues.add('invalid_usage');
    }
    if (isShared) _checkShared(issues, json['settlement_status']);
    reasons = List.unmodifiable(issues);
  }

  late final Expense expense;
  // Viewer-scoped only: never copy exact private amounts to the workspace.
  late final ({String amount, FxSnapshot fx})? privatePurchase;

  ({String amount, FxSnapshot fx})? _purchase(Object? source) {
    if (expense.visibility != ExpenseVisibility.private ||
        expense.createdBy != expense.paidBy ||
        ledger != null ||
        source is! Map<String, dynamic>) {
      return null;
    }
    final amount = source['total_amount'];
    final rate = source['fx_rate'];
    if (amount is! String ||
        rate is! String ||
        !RegExp(r'^\d{1,20}(?:\.\d{1,4})?$').hasMatch(amount) ||
        !RegExp(r'^\d{1,18}(?:\.\d{1,12})?$').hasMatch(rate) ||
        double.parse(amount) != expense.totalAmount ||
        double.parse(rate) != expense.fxRate ||
        expense.fxRate <= 0) {
      return null;
    }
    return (amount: amount, fx: FxSnapshot.manualActual(rate: rate));
  }

  final String usageType;
  final bool legacyClosed, waiting;
  final String? batchId;
  final ExpenseCurrencyLedger? ledger;
  late final List<String> reasons;
  final List<SettlementShare> shares;

  /// Keyed by user for the join, including participants lacking a minor.
  late final Map<String, ({String id, num amount})> participants;
  final SettlementKind settlementKind;
  final num _original;
  final num _base;

  /// Server permission only, not an action verdict. Use the projection's
  /// canConfirmDirectReceipt after reconciling the records and catalog.
  final bool serverReceiptGrant;

  bool get isShared =>
      expense.visibility == ExpenseVisibility.trip &&
      usageType == 'shared' &&
      !expense.isDeposit &&
      expense.paymentType == 'personal';

  bool matchesDisplay(int originalExponent, int baseExponent) {
    final data = ledger;
    if (data == null ||
        !_renders(data.originalAmountMinor, _original, originalExponent) ||
        !_renders(data.baseAmountMinor, _base, baseExponent) ||
        double.parse(data.fx.rate) != expense.fxRate) {
      return false;
    }
    for (final share in shares) {
      final participant = participants[share.userId];
      final minor = share.amountMinor;
      if (participant == null ||
          minor == null ||
          !_renders(minor, participant.amount, baseExponent)) {
        return false;
      }
    }
    return true;
  }

  // Both the receipt action and projection consume the same row verdict.
  void _checkShared(Set<String> issues, Object? status) {
    final data = ledger;
    if (data == null || data.fx.kind == FxKind.legacyUnknown) {
      issues.add('legacy');
      return;
    }
    final same = data.originalCurrency == data.baseCurrency;
    if (data.originalCurrency != expense.currency ||
        same != (data.fx.kind == FxKind.sameCurrency) ||
        (same && data.originalAmountMinor != data.baseAmountMinor)) {
      issues.add('currency_mismatch');
    }

    final participants = expense.splitMembers.toSet();
    if (shares.isEmpty || participants.length != expense.splitMembers.length) {
      issues.add('missing_minor');
    }
    var total = BigInt.zero;
    var external = false;
    var pending = false;
    for (final share in shares) {
      final amount = share.amountMinor;
      if (!participants.remove(share.userId) || amount == null) {
        issues.add('missing_minor');
        continue;
      }
      total += amount;
      if (amount == BigInt.zero || share.userId == expense.paidBy) continue;
      external = true;
      if (!share.isSettled) pending = true;
      if (share.isSettled != (share.settledAt != null) ||
          expense.settledSplits[share.userId] != share.isSettled) {
        issues.add('ambiguous_status');
      }
    }
    if (participants.isNotEmpty) issues.add('missing_minor');
    if (total != data.baseAmountMinor) issues.add('sum_mismatch');

    final unclosed = status == 'unsplit' || status == 'unsettled';
    final consistent = switch (settlementKind) {
      SettlementKind.open => unclosed && pending,
      SettlementKind.direct => status == 'settled' && external && !pending,
      // Batch shares never acquire synthetic direct receipt flags.
      SettlementKind.batch => external && (unclosed || status == 'settled'),
      SettlementKind.notRequired => unclosed && !external,
      SettlementKind.review => issues.isNotEmpty,
    };
    if (!consistent) issues.add('ambiguous_status');
  }

  static SettlementShare _share(Object? value) {
    final row = _object(value);
    if (!row.containsKey('settled_at') ||
        row.keys.any((key) => !_shareFields.contains(key))) {
      throw const FormatException('Invalid settlement share shape');
    }
    final amount = row['amount_minor'];
    final settledAt = row['settled_at'];
    return (
      userId: _text(row['user_id']),
      amountMinor: amount == null ? null : _unsigned(amount),
      isSettled: _flag(row['is_settled']),
      settledAt: settledAt == null ? null : _instant(settledAt),
    );
  }

  static ExpenseCurrencyLedger? _ledger(Map<String, dynamic> row) {
    if (row['ledger'] == null) return null;
    final data = _object(row['ledger']);
    final confirmedAt = _checkProvenance(data);
    final original = _unsigned(data['original_amount_minor']);
    final base = _unsigned(data['base_amount_minor']);
    final expenseId = data['expense_id'];
    if (expenseId != row['id']) {
      throw const FormatException('Ledger expense mismatch');
    }
    final rawRate = data['fx_to_base'];
    final rate = _rate(rawRate);
    final tripId = _text(row['trip_id']);
    if (expenseId == null) throw const FormatException('Missing expense_id');
    return ExpenseCurrencyLedger(
      expenseId: expenseId.toString(),
      tripId: tripId,
      originalAmountMinor: original,
      originalCurrency: data['original_currency'] as String,
      baseAmountMinor: base,
      baseCurrency: data['base_currency'] as String,
      fx: FxSnapshot.fromJson(
        rawRate is String ? data : {...data, 'fx_to_base': rate},
      ),
      confirmedBy: data['confirmed_by'] as String?,
      confirmedAt: confirmedAt,
    );
  }

  // Old numeric JSON may stringify as 1.23456e-7. Move the decimal point
  // in the round-trip digits, never round to a fixed number of places.
  // New decimal text goes unchanged through FxSnapshot's strict parser.
  static String _rate(Object? value) {
    if (value is String) return value;
    if (value is! num || !value.isFinite || value <= 0) {
      throw const FormatException('Invalid numeric FX rate');
    }
    final text = value.toString();
    final e = text.indexOf('e-');
    if (e < 0) return text;
    final digits = text.substring(0, e).replaceFirst('.', '');
    final places = int.parse(text.substring(e + 2));
    return '0.${digits.padLeft(digits.length + places - 1, '0')}';
  }
}

final _decimal = RegExp(r'^-?[0-9]+$');

BigInt _integer(Object? value) {
  if (value is! String || !_decimal.hasMatch(value)) {
    throw const FormatException('Expected decimal integer string');
  }
  return BigInt.parse(value);
}

BigInt _unsigned(Object? value) {
  final result = _integer(value);
  if (result.isNegative) {
    throw const FormatException('Negative amount or revision');
  }
  return result;
}

String _text(Object? value) =>
    value is String && value.trim().isNotEmpty
        ? value
        : throw const FormatException('Expected nonempty string');

int _count(Object? value) =>
    value is int && value >= 0
        ? value
        : throw const FormatException('Expected nonnegative count');

bool _flag(Object? value) =>
    value is bool ? value : throw const FormatException('Expected boolean');

List<dynamic> _list(Object? value) =>
    value is List ? value : throw const FormatException('Expected list');

Map<String, dynamic> _object(Object? value) =>
    value is Map<String, dynamic>
        ? value
        : throw const FormatException('Expected object');
