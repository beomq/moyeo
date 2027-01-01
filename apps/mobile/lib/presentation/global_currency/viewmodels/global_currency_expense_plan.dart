import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';

/// Exact, UI-built write plan for the v2 currency boundary.
class GlobalCurrencyExpensePlan {
  const GlobalCurrencyExpensePlan._({
    required this.title,
    required this.originalAmountMinor,
    required this.originalCurrency,
    required this.baseCurrency,
    required this.baseAmountMinor,
    required this.fx,
    required this.paidBy,
    required this.participantIds,
    required this.participantAmountsMinor,
  });

  factory GlobalCurrencyExpensePlan.build({
    required List<CurrencyCatalogEntry> catalog,
    required String title,
    required String amountText,
    required String originalCurrency,
    required String baseCurrency,
    required String rateText,
    required String paidBy,
    required List<String> participantIds,
    FxSnapshot? reference,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) throw const FormatException('지출 내용을 입력해 주세요.');
    if (paidBy.isEmpty) throw const FormatException('결제자를 선택해 주세요.');
    final participants = participantIds.toSet().toList()..sort();
    if (participants.isEmpty) {
      throw const FormatException('정산 수혜자를 한 명 이상 선택해 주세요.');
    }
    final originalExponent = _exponent(catalog, originalCurrency);
    final baseExponent = _exponent(catalog, baseCurrency);
    final originalMinor = MoneyMinor.parse(
      amountText.trim(),
      exponent: originalExponent,
    );
    if (originalMinor <= BigInt.zero) {
      throw const FormatException('금액은 0보다 커야 해요.');
    }

    if (originalCurrency == baseCurrency) {
      final split = MoneyMinor.equalSplit(originalMinor, participants);
      return GlobalCurrencyExpensePlan._(
        title: cleanTitle,
        originalAmountMinor: originalMinor,
        originalCurrency: originalCurrency,
        baseCurrency: baseCurrency,
        baseAmountMinor: originalMinor,
        fx: FxSnapshot.sameCurrency(),
        paidBy: paidBy,
        participantIds: participants,
        participantAmountsMinor: [for (final id in participants) split[id]!],
      );
    }

    final cleanRate = reference?.rate ?? rateText.trim();
    if (cleanRate.isEmpty) {
      return GlobalCurrencyExpensePlan._(
        title: cleanTitle,
        originalAmountMinor: originalMinor,
        originalCurrency: originalCurrency,
        baseCurrency: baseCurrency,
        baseAmountMinor: null,
        fx: null,
        paidBy: paidBy,
        participantIds: participants,
        participantAmountsMinor: const [],
      );
    }

    final rate = DecimalRate.parse(cleanRate);
    final baseMinor = MoneyMinor.convert(
      originalMinor: originalMinor,
      originalExponent: originalExponent,
      baseExponent: baseExponent,
      rate: rate,
    );
    final split = MoneyMinor.equalSplit(baseMinor, participants);
    return GlobalCurrencyExpensePlan._(
      title: cleanTitle,
      originalAmountMinor: originalMinor,
      originalCurrency: originalCurrency,
      baseCurrency: baseCurrency,
      baseAmountMinor: baseMinor,
      fx: reference ?? FxSnapshot.manualActual(rate: cleanRate),
      paidBy: paidBy,
      participantIds: participants,
      participantAmountsMinor: [for (final id in participants) split[id]!],
    );
  }

  final String title;
  final BigInt originalAmountMinor;
  final String originalCurrency;
  final String baseCurrency;
  final BigInt? baseAmountMinor;
  final FxSnapshot? fx;
  final String paidBy;
  final List<String> participantIds;
  final List<BigInt> participantAmountsMinor;

  bool get isDraft => fx == null;
}

int _exponent(List<CurrencyCatalogEntry> catalog, String currency) {
  for (final entry in catalog) {
    if (entry.code == currency && entry.active) return entry.exponent;
  }
  throw FormatException('지원하지 않는 통화예요: $currency');
}
