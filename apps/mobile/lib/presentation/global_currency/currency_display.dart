import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';

/// A presentation-only estimate in the user's My Page display currency.
/// Settlement continues to use the stored base amount/minor-unit ledger.
class ApproximateCurrencyDisplay {
  const ApproximateCurrencyDisplay._({
    required this.currency,
    this.amount,
    BigInt? won,
  }) : _won = won;

  /// The purchase rate is already per unit, including for 100-unit quotes.
  factory ApproximateCurrencyDisplay.fromPrivatePurchase(
    Expense expense,
    SettlementRead? read,
  ) {
    const unavailable = ApproximateCurrencyDisplay._(currency: 'KRW');
    if (read == null ||
        !read.current ||
        read.snapshot.baseCurrency != 'KRW' ||
        read.snapshot.exponent != 0) {
      return unavailable;
    }
    final row = read.byExpenseId[expense.id];
    final purchase = row?.privatePurchase;
    final exponent = read.catalog[expense.currency]?.exponent;
    if (!identical(row?.expense, expense) ||
        purchase == null ||
        exponent == null) {
      return unavailable;
    }
    try {
      return ApproximateCurrencyDisplay.fromWonSnapshot(
        originalAmountMinor: MoneyMinor.parse(
          purchase.amount,
          exponent: exponent,
        ),
        originalExponent: exponent,
        fx: purchase.fx,
      );
    } on FormatException {
      return unavailable;
    }
  }

  /// Foreign principal with a direct KRW snapshot, not the rounded ledger sum.
  factory ApproximateCurrencyDisplay.fromWonSnapshot({
    required BigInt originalAmountMinor,
    required int? originalExponent,
    required FxSnapshot fx,
  }) {
    if (originalExponent == null ||
        (fx.kind != FxKind.manualActual && fx.kind != FxKind.reference)) {
      return const ApproximateCurrencyDisplay._(currency: 'KRW');
    }
    final rate = DecimalRate.parse(fx.rate);
    // Both denominators are powers of ten. Round only the final product.
    final scale = originalExponent + rate.denominator.toString().length - 1;
    return ApproximateCurrencyDisplay._fromWon(
      FxQuote.krwCeiling(
        amount: '${originalAmountMinor * rate.numerator}e-$scale',
        sourceRate: 1,
        krwRate: 1,
      ),
    );
  }

  factory ApproximateCurrencyDisplay._fromWon(BigInt? won) {
    final numeric = won?.toDouble();
    return ApproximateCurrencyDisplay._(
      currency: 'KRW',
      won: won,
      amount: numeric != null && numeric.isFinite ? numeric : null,
    );
  }

  factory ApproximateCurrencyDisplay.resolve({
    required BigInt originalAmountMinor,
    required int originalExponent,
    required String originalCurrency,
    required String displayCurrency,
    required String ratesBaseCurrency,
    required Map<String, double>? rates,
  }) => ApproximateCurrencyDisplay._convert(
    original: MoneyMinor.format(
      originalAmountMinor,
      exponent: originalExponent,
    ),
    originalCurrency: originalCurrency,
    displayCurrency: displayCurrency,
    ratesBaseCurrency: ratesBaseCurrency,
    rates: rates,
  );

  factory ApproximateCurrencyDisplay.fromKnownMinor({
    required BigInt amountMinor,
    required int exponent,
    required String currency,
  }) => ApproximateCurrencyDisplay.resolve(
    originalAmountMinor: amountMinor,
    originalExponent: exponent,
    originalCurrency: currency,
    displayCurrency: currency,
    ratesBaseCurrency: currency,
    rates: null,
  );

  factory ApproximateCurrencyDisplay.fromMajor({
    required double originalAmount,
    required String originalCurrency,
    required String displayCurrency,
    required String ratesBaseCurrency,
    required Map<String, double>? rates,
  }) => ApproximateCurrencyDisplay._convert(
    original: originalAmount.toString(),
    originalCurrency: originalCurrency,
    displayCurrency: displayCurrency,
    ratesBaseCurrency: ratesBaseCurrency,
    rates: rates,
  );

  factory ApproximateCurrencyDisplay._convert({
    required String original,
    required String originalCurrency,
    required String displayCurrency,
    required String ratesBaseCurrency,
    required Map<String, double>? rates,
  }) {
    if (displayCurrency == 'KRW') {
      double? rate(String code) =>
          originalCurrency == displayCurrency || code == ratesBaseCurrency
              ? 1.0
              : rates?[code];
      final source = rate(originalCurrency);
      final target = rate(displayCurrency);
      final won =
          source == null || target == null
              ? null
              : FxQuote.krwCeiling(
                amount: original,
                sourceRate: source,
                krwRate: target,
              );
      return ApproximateCurrencyDisplay._fromWon(won);
    }
    return ApproximateCurrencyDisplay._(
      currency: displayCurrency,
      amount: CurrencyUtil.tryConvert(
        amount: double.parse(original),
        fromCurrency: originalCurrency,
        toCurrency: displayCurrency,
        ratesBaseCurrency: ratesBaseCurrency,
        rates: rates,
      ),
    );
  }

  final String currency;
  final BigInt? _won;

  /// Numeric convenience only; the label does not narrow KRW to a double.
  final double? amount;

  bool get isAvailable => _won != null || amount != null;

  String get label {
    if (_won != null) return '약 ${CurrencyUtil.formatWon(_won)}';
    return amount == null
        ? '$currency 환산 정보 없음'
        : '약 ${CurrencyUtil.formatAmount(amount!, currency)}';
  }
}
