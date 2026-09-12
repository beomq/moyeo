import 'package:moyeo/core/util/money_minor.dart';

enum FxKind {
  sameCurrency('same_currency'),
  reference('reference'),
  manualActual('manual_actual'),
  legacyUnknown('legacy_unknown');

  const FxKind(this.wireName);
  final String wireName;

  static FxKind fromWire(String value) => values.firstWhere(
        (kind) => kind.wireName == value,
        orElse: () => throw FormatException('Unknown fx_kind', value),
      );
}

enum ExpenseUsageType {
  shared('shared'),
  individual('individual');

  const ExpenseUsageType(this.wireName);
  final String wireName;

  static ExpenseUsageType fromWire(String value) => values.firstWhere(
        (type) => type.wireName == value,
        orElse: () => throw FormatException('Unknown usage_type', value),
      );
}

/// Immutable rate and provenance snapshot. New writes cannot construct
/// `legacy_unknown`, and no constructor invents a missing rate.
class FxSnapshot {
  FxSnapshot._({
    required this.rate,
    required this.kind,
    this.provider,
    this.quotedAt,
    this.rateDate,
    this.fetchedAt,
  });

  factory FxSnapshot.sameCurrency() => FxSnapshot._(
        rate: '1',
        kind: FxKind.sameCurrency,
      );

  factory FxSnapshot.reference({
    required String rate,
    required String provider,
    required DateTime quotedAt,
    required String rateDate,
    required DateTime fetchedAt,
  }) {
    _validateRate(rate);
    if (provider.trim().isEmpty) {
      throw ArgumentError.value(provider, 'provider', 'is empty');
    }
    _validateDate(rateDate);
    return FxSnapshot._(
      rate: rate,
      kind: FxKind.reference,
      provider: provider,
      quotedAt: quotedAt,
      rateDate: rateDate,
      fetchedAt: fetchedAt,
    );
  }

  factory FxSnapshot.manualActual({required String rate}) {
    _validateRate(rate);
    return FxSnapshot._(rate: rate, kind: FxKind.manualActual);
  }

  factory FxSnapshot.fromJson(Map<String, dynamic> json) {
    final rate = _requiredText(json, 'fx_to_base');
    _validateRate(rate);
    final kind = FxKind.fromWire(_requiredText(json, 'fx_kind'));
    final provider = _optionalText(json['provider']);
    final quotedAt = _optionalInstant(json['quoted_at']);
    final rateDate = _optionalText(json['rate_date']);
    final fetchedAt = _optionalInstant(json['fetched_at']);
    if (rateDate != null) _validateDate(rateDate);
    if (kind == FxKind.sameCurrency &&
        (!DecimalRate.parse(rate).isOne ||
            provider != null ||
            quotedAt != null ||
            rateDate != null ||
            fetchedAt != null)) {
      throw const FormatException('Invalid same-currency provenance');
    }
    if (kind == FxKind.reference &&
        (provider == null ||
            quotedAt == null ||
            rateDate == null ||
            fetchedAt == null)) {
      throw const FormatException('Incomplete reference-rate provenance');
    }
    if (kind == FxKind.manualActual &&
        (provider != null ||
            quotedAt != null ||
            rateDate != null ||
            fetchedAt != null)) {
      throw const FormatException('Invalid manual-rate provenance');
    }
    return FxSnapshot._(
      rate: rate,
      kind: kind,
      provider: provider,
      quotedAt: quotedAt,
      rateDate: rateDate,
      fetchedAt: fetchedAt,
    );
  }

  final String rate;
  final FxKind kind;
  final String? provider;
  final DateTime? quotedAt;
  final String? rateDate;
  final DateTime? fetchedAt;

  Map<String, Object?> toBaseChangeJson() => {
        'fx_to_new_base': rate,
        'fx_kind': kind.wireName,
        'provider': provider,
        'quoted_at': _instant(quotedAt),
        'rate_date': rateDate,
        'fetched_at': _instant(fetchedAt),
      };
}

class CurrencyCatalogEntry {
  const CurrencyCatalogEntry({
    required this.code,
    required this.exponent,
    required this.active,
  });

  factory CurrencyCatalogEntry.fromJson(Map<String, dynamic> json) {
    final exponent = _requiredInt(json, 'exponent');
    if (exponent < 0 || exponent > 4) {
      throw FormatException('Unsupported currency exponent', exponent);
    }
    return CurrencyCatalogEntry(
      code: _requiredText(json, 'code'),
      exponent: exponent,
      active: _requiredBool(json, 'active'),
    );
  }

  final String code;
  final int exponent;
  final bool active;
}

class ExpenseCurrencyLedger {
  const ExpenseCurrencyLedger({
    required this.expenseId,
    required this.tripId,
    required this.originalAmountMinor,
    required this.originalCurrency,
    required this.baseAmountMinor,
    required this.baseCurrency,
    required this.fx,
    required this.confirmedBy,
    required this.confirmedAt,
  });

  factory ExpenseCurrencyLedger.fromJson(Map<String, dynamic> json) {
    final expense = _requiredMap(json, 'expenses');
    return ExpenseCurrencyLedger(
      expenseId: _requiredText(json, 'expense_id'),
      tripId: _requiredText(expense, 'trip_id'),
      originalAmountMinor: _requiredBigInt(json, 'original_amount_minor'),
      originalCurrency: _requiredText(json, 'original_currency'),
      baseAmountMinor: _requiredBigInt(json, 'base_amount_minor'),
      baseCurrency: _requiredText(json, 'base_currency'),
      fx: FxSnapshot.fromJson(json),
      confirmedBy: _optionalText(json['confirmed_by']),
      confirmedAt: _requiredInstant(json, 'confirmed_at'),
    );
  }

  final String expenseId;
  final String tripId;
  final BigInt originalAmountMinor;
  final String originalCurrency;
  final BigInt baseAmountMinor;
  final String baseCurrency;
  final FxSnapshot fx;
  final String? confirmedBy;
  final DateTime confirmedAt;
}

class ExpenseCurrencyDraft {
  const ExpenseCurrencyDraft({
    required this.id,
    required this.tripId,
    required this.scheduleId,
    required this.placeId,
    required this.title,
    required this.originalAmountMinor,
    required this.originalCurrency,
    required this.paidBy,
    required this.expenseDate,
    required this.memo,
    required this.usageType,
    required this.participantIds,
    required this.createdBy,
    required this.idempotencyKey,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ExpenseCurrencyDraft.fromJson(Map<String, dynamic> json) =>
      ExpenseCurrencyDraft(
        id: _requiredText(json, 'id'),
        tripId: _requiredText(json, 'trip_id'),
        scheduleId: _optionalText(json['schedule_id']),
        placeId: _optionalText(json['place_id']),
        title: _requiredText(json, 'title'),
        originalAmountMinor: _requiredBigInt(json, 'total_amount_minor'),
        originalCurrency: _requiredText(json, 'currency'),
        paidBy: _requiredText(json, 'paid_by'),
        expenseDate: _requiredText(json, 'expense_date'),
        memo: _optionalText(json['memo']),
        usageType: ExpenseUsageType.fromWire(
          _requiredText(json, 'usage_type'),
        ),
        participantIds: _requiredStringList(json, 'participant_ids'),
        createdBy: _requiredText(json, 'created_by'),
        idempotencyKey: _requiredText(json, 'idempotency_key'),
        createdAt: _requiredInstant(json, 'created_at'),
        updatedAt: _requiredInstant(json, 'updated_at'),
      );

  final String id;
  final String tripId;
  final String? scheduleId;
  final String? placeId;
  final String title;
  final BigInt originalAmountMinor;
  final String originalCurrency;
  final String paidBy;
  final String expenseDate;
  final String? memo;
  final ExpenseUsageType usageType;
  final List<String> participantIds;
  final String createdBy;
  final String idempotencyKey;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class TripCurrencySummary {
  const TripCurrencySummary({
    required this.baseCurrency,
    required this.confirmedTotalMinor,
    required this.draftCount,
    required this.isComplete,
  });

  factory TripCurrencySummary.fromJson(Map<String, dynamic> json) =>
      TripCurrencySummary(
        baseCurrency: _requiredText(json, 'base_currency'),
        confirmedTotalMinor: _requiredBigInt(
          json,
          'confirmed_total_minor',
        ),
        draftCount: _requiredBigInt(json, 'draft_count'),
        isComplete: _requiredBool(json, 'is_complete'),
      );

  final String baseCurrency;
  final BigInt confirmedTotalMinor;
  final BigInt draftCount;

  /// False means callers must not present [confirmedTotalMinor] as the final
  /// trip settlement total.
  final bool isComplete;
}

void _validateRate(String value) => DecimalRate.parse(value);

void _validateDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw FormatException('Invalid date', value);
  }
}

String? _instant(DateTime? value) => value?.toUtc().toIso8601String();
String _requiredText(Map<String, dynamic> json, String key) =>
    _optionalText(json[key]) ?? (throw FormatException('Missing $key'));
String? _optionalText(Object? value) => value?.toString();
int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  return int.parse(value.toString());
}
bool _requiredBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is bool) return value;
  throw FormatException('Invalid $key', value);
}
BigInt _requiredBigInt(Map<String, dynamic> json, String key) =>
    BigInt.parse(_requiredText(json, key));
DateTime _requiredInstant(Map<String, dynamic> json, String key) =>
    DateTime.parse(_requiredText(json, key));
DateTime? _optionalInstant(Object? value) =>
    value == null ? null : DateTime.parse(value.toString());
Map<String, dynamic> _requiredMap(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw FormatException('Invalid $key', value);
}
List<String> _requiredStringList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) throw FormatException('Invalid $key', value);
  return List.unmodifiable(value.map((item) => item.toString()));
}
