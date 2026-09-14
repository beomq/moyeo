import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/money_minor.dart';

/// A presentation-only estimate in the user's My Page display currency.
/// Settlement continues to use the stored base amount/minor-unit ledger.
class ApproximateCurrencyDisplay {
  const ApproximateCurrencyDisplay._({required this.currency, this.amount});

  factory ApproximateCurrencyDisplay.resolve({
    required BigInt originalAmountMinor,
    required int originalExponent,
    required String originalCurrency,
    required String displayCurrency,
    required String ratesBaseCurrency,
    required Map<String, double>? rates,
  }) {
    final original = double.tryParse(
      MoneyMinor.format(originalAmountMinor, exponent: originalExponent),
    );
    final converted =
        original == null
            ? null
            : CurrencyUtil.tryConvert(
              amount: original,
              fromCurrency: originalCurrency,
              toCurrency: displayCurrency,
              ratesBaseCurrency: ratesBaseCurrency,
              rates: rates,
            );
    return ApproximateCurrencyDisplay._(
      currency: displayCurrency,
      amount: converted,
    );
  }

  factory ApproximateCurrencyDisplay.fromKnownMinor({
    required BigInt amountMinor,
    required int exponent,
    required String currency,
  }) => ApproximateCurrencyDisplay._(
    currency: currency,
    amount: double.tryParse(MoneyMinor.format(amountMinor, exponent: exponent)),
  );

  factory ApproximateCurrencyDisplay.fromMajor({
    required double originalAmount,
    required String originalCurrency,
    required String displayCurrency,
    required String ratesBaseCurrency,
    required Map<String, double>? rates,
  }) => ApproximateCurrencyDisplay._(
    currency: displayCurrency,
    amount: CurrencyUtil.tryConvert(
      amount: originalAmount,
      fromCurrency: originalCurrency,
      toCurrency: displayCurrency,
      ratesBaseCurrency: ratesBaseCurrency,
      rates: rates,
    ),
  );

  final String currency;
  final double? amount;

  bool get isAvailable => amount != null;

  String get label =>
      amount == null
          ? '$currency 환산 정보 없음'
          : '약 ${CurrencyUtil.formatAmount(amount!, currency)}';
}
