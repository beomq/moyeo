part of 'settlement_snapshot.dart';

const _shareFields = {'user_id', 'amount_minor', 'is_settled', 'settled_at'};
const _participantFields = {
  'id',
  'expense_id',
  'user_id',
  'amount',
  'is_settled',
  'settled_at',
};
final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

String _identifier(Object? value) {
  final id = _text(value);
  if (!_uuid.hasMatch(id)) throw const FormatException('Invalid wire UUID');
  return id;
}

num _number(Object? value) {
  if (value is! num || !value.isFinite || value < 0) {
    throw const FormatException('Invalid compatibility amount');
  }
  return value;
}

// Render forward only. A fractional JSON number may already have rounded
// to binary64. For integer tokens compare the exact whole-unit value.
bool _renders(BigInt minor, num amount, int exponent) {
  if (amount is int) {
    return minor == BigInt.from(amount) * BigInt.from(10).pow(exponent);
  }
  return double.parse(MoneyMinor.format(minor, exponent: exponent)) == amount;
}

Map<String, ({String id, num amount})> _checkParticipants(
  Map<String, dynamic> row,
  List<SettlementShare> shares,
  ExpenseCurrencyLedger? ledger,
  Set<String> issues,
) {
  final participants = _list(row['expense_participants']).map(_object).toList();
  final expenseId = row['id'];
  if (expenseId is! String || row['paid_by'] is! String) {
    throw const FormatException('Invalid expense identity');
  }
  // Older records have opaque party keys. Never mix them with UUIDs.
  const parentKeys = ['id', 'trip_id', 'paid_by', 'created_by'];
  final uuidKeys = [
    for (final key in parentKeys) row[key],
    for (final p in participants) p['user_id'],
    for (final share in shares) share.userId,
  ].any((key) => key is String && _uuid.hasMatch(key.toLowerCase()));
  if (uuidKeys) {
    for (final key in parentKeys) {
      _identifier(row[key]);
    }
    if (ledger?.confirmedBy != null) _identifier(ledger?.confirmedBy);
  }
  final ids = <String>{};
  final entries = <String, ({String id, num amount})>{};
  final byUser = <String, ({bool received, DateTime? stamp})>{};
  for (final p in participants) {
    final user = _text(p['user_id']);
    final amount = _number(p['amount']);
    final received = _flag(p['is_settled']);
    if (p.keys.any((key) => !_participantFields.contains(key))) {
      throw const FormatException('Unknown participant fields');
    }
    final id = _identifier(p['id']);
    entries[user] = (id: id, amount: amount);
    if (uuidKeys) _identifier(user);
    if (!ids.add(id) ||
        byUser.containsKey(user) ||
        p['expense_id'] != expenseId ||
        !p.containsKey('settled_at')) {
      throw const FormatException(
        'Inconsistent participant identity or fields',
      );
    }
    final stamp = p['settled_at'];
    byUser[user] = (
      received: received,
      stamp: stamp == null ? null : _instant(stamp),
    );
  }
  for (final share in shares) {
    if (uuidKeys) _identifier(share.userId);
    final p = byUser.remove(share.userId);
    if (p == null) {
      issues.add('missing_minor');
      continue;
    }
    if (share.isSettled != p.received || share.settledAt != p.stamp) {
      issues.add('ambiguous_status');
    }
  }
  return Map.unmodifiable(entries);
}

final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _instantPattern = RegExp(
  r'^\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d'
  r'(?:\.\d{1,6})?(?:Z|[+-](?:(?:0\d|1[0-3]):[0-5]\d|14:00))$',
);

// DateTime.parse normalizes out-of-range components. Check the civil date
// before applying a zone offset, which may legitimately change the UTC day.
void _civilDate(String date) {
  if (!_datePattern.hasMatch(date)) throw const FormatException('Invalid date');
  final year = int.parse(date.substring(0, 4));
  final month = int.parse(date.substring(5, 7));
  final day = int.parse(date.substring(8));
  final normalized = DateTime.utc(year, month, day);
  if (year == 0 ||
      normalized.year != year ||
      normalized.month != month ||
      normalized.day != day) {
    throw const FormatException('Invalid calendar date');
  }
}

DateTime _instant(Object? raw) {
  final text = _text(raw);
  if (!_instantPattern.hasMatch(text)) {
    throw const FormatException('Invalid settlement instant');
  }
  _civilDate(text.substring(0, 10));
  return DateTime.parse(text);
}

const _ledgerFields = {
  'expense_id',
  'original_currency',
  'original_amount_minor',
  'base_currency',
  'base_amount_minor',
  'fx_to_base',
  'fx_kind',
  'provider',
  'quoted_at',
  'rate_date',
  'fetched_at',
  'confirmed_by',
  'confirmed_at',
};
final _currency = RegExp(r'^[A-Z]{3}$');

DateTime _checkProvenance(Map<String, dynamic> data) {
  if (data.keys.any((key) => !_ledgerFields.contains(key))) {
    throw const FormatException('Unexpected ledger fields');
  }
  for (final key in ['original_currency', 'base_currency']) {
    if (!_currency.hasMatch(_text(data[key]))) {
      throw const FormatException('Invalid ledger currency');
    }
  }
  final kind = FxKind.fromWire(_text(data['fx_kind']));
  final confirmedAt = _instant(data['confirmed_at']);
  // confirmed_by may be null after profile deletion (ON DELETE SET NULL).
  if (data['confirmed_by'] != null) _text(data['confirmed_by']);
  if (kind == FxKind.reference || data['provider'] != null) {
    _text(data['provider']);
  }
  for (final key in ['quoted_at', 'fetched_at']) {
    if (kind == FxKind.reference || data[key] != null) _instant(data[key]);
  }
  if (kind == FxKind.reference || data['rate_date'] != null) {
    _civilDate(_text(data['rate_date']));
  }
  return confirmedAt;
}
