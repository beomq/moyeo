import 'package:moyeo/data/models/global_currency_models.dart';

class ExpenseV2Create {
  const ExpenseV2Create({
    required this.tripId,
    this.scheduleId,
    this.placeId,
    required this.title,
    required this.originalAmountMinor,
    required this.originalCurrency,
    required this.baseAmountMinor,
    required this.fx,
    required this.paidBy,
    required this.expenseDate,
    this.memo,
    required this.usageType,
    required this.participantIds,
    required this.participantAmountsMinor,
    required this.idempotencyKey,
  });

  final String tripId;
  final String? scheduleId;
  final String? placeId;
  final String title;
  final BigInt originalAmountMinor;
  final String originalCurrency;
  final BigInt baseAmountMinor;
  final FxSnapshot fx;
  final String paidBy;
  final String expenseDate;
  final String? memo;
  final ExpenseUsageType usageType;
  final List<String> participantIds;
  final List<BigInt> participantAmountsMinor;
  final String idempotencyKey;

  Map<String, Object?> toRpcParams() => {
        'p_trip_id': tripId,
        'p_schedule_id': scheduleId,
        'p_place_id': placeId,
        'p_title': title,
        'p_original_amount_minor': originalAmountMinor.toString(),
        'p_original_currency': originalCurrency,
        'p_base_amount_minor': baseAmountMinor.toString(),
        ..._fxParams(fx),
        'p_paid_by': paidBy,
        'p_expense_date': expenseDate,
        'p_memo': memo,
        'p_usage_type': usageType.wireName,
        'p_participant_ids': participantIds,
        'p_participant_amounts_minor': _minorStrings(
          participantAmountsMinor,
        ),
        'p_idempotency_key': idempotencyKey,
      };
}

class ExpenseV2Update {
  const ExpenseV2Update({
    required this.expenseId,
    required this.originalAmountMinor,
    required this.originalCurrency,
    required this.baseAmountMinor,
    required this.fx,
    required this.participantIds,
    required this.participantAmountsMinor,
  });

  final String expenseId;
  final BigInt originalAmountMinor;
  final String originalCurrency;
  final BigInt baseAmountMinor;
  final FxSnapshot fx;
  final List<String> participantIds;
  final List<BigInt> participantAmountsMinor;

  Map<String, Object?> toAmountChange() => {
    'original_amount_minor': '$originalAmountMinor',
    'original_currency': originalCurrency,
    'base_amount_minor': '$baseAmountMinor',
    for (final entry in _fxParams(fx).entries)
      if (entry.value != null) entry.key.substring(2): entry.value,
    'shares': {
      for (var i = 0; i < participantIds.length; i++)
        participantIds[i]: '${participantAmountsMinor[i]}',
    },
  };

  Map<String, Object?> toRpcParams() => {
        'p_expense_id': expenseId,
        'p_original_amount_minor': originalAmountMinor.toString(),
        'p_original_currency': originalCurrency,
        'p_base_amount_minor': baseAmountMinor.toString(),
        ..._fxParams(fx),
        'p_participant_ids': participantIds,
        'p_participant_amounts_minor': _minorStrings(
          participantAmountsMinor,
        ),
      };
}

class ExpenseCurrencyDraftCreate {
  const ExpenseCurrencyDraftCreate({
    required this.tripId,
    this.scheduleId,
    this.placeId,
    required this.title,
    required this.originalAmountMinor,
    required this.originalCurrency,
    required this.paidBy,
    required this.expenseDate,
    this.memo,
    required this.usageType,
    required this.participantIds,
    required this.idempotencyKey,
  });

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
  final String idempotencyKey;

  Map<String, Object?> toRpcParams() => {
        'p_trip_id': tripId,
        'p_schedule_id': scheduleId,
        'p_place_id': placeId,
        'p_title': title,
        'p_original_amount_minor': originalAmountMinor.toString(),
        'p_original_currency': originalCurrency,
        'p_paid_by': paidBy,
        'p_expense_date': expenseDate,
        'p_memo': memo,
        'p_usage_type': usageType.wireName,
        'p_participant_ids': participantIds,
        'p_idempotency_key': idempotencyKey,
      };
}

class ExpenseCurrencyDraftFinalize {
  const ExpenseCurrencyDraftFinalize({
    required this.draftId,
    required this.baseAmountMinor,
    required this.fx,
    required this.participantAmountsMinor,
  });

  final String draftId;
  final BigInt baseAmountMinor;
  final FxSnapshot fx;
  final List<BigInt> participantAmountsMinor;

  Map<String, Object?> toRpcParams() => {
        'p_draft_id': draftId,
        'p_base_amount_minor': baseAmountMinor.toString(),
        ..._fxParams(fx),
        'p_participant_amounts_minor': _minorStrings(
          participantAmountsMinor,
        ),
      };
}

Map<String, Object?> _fxParams(FxSnapshot fx) => {
      'p_fx_to_base': fx.rate,
      'p_fx_kind': fx.kind.wireName,
      'p_provider': fx.provider,
      'p_quoted_at': fx.quotedAt?.toUtc().toIso8601String(),
      'p_rate_date': fx.rateDate,
      'p_fetched_at': fx.fetchedAt?.toUtc().toIso8601String(),
    };

List<String> _minorStrings(Iterable<BigInt> values) =>
    List.unmodifiable(values.map((value) => value.toString()));
