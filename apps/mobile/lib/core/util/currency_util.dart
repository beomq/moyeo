import 'package:moyeo/core/util/fx_quote.dart';

/// 통화 환산·환율 표시 공통 유틸.
///
/// rates: 기준 통화(base) 1단위당 각 통화 금액. open.er-api `latest/{base}` 형식.
/// 즉 `rates[target]` = (1 base 가 몇 target 인지). 따라서 1 target = 1 / rates[target] base.
class CurrencyUtil {
  CurrencyUtil._();

  static const Map<String, String> _symbols = {
    'KRW': '₩',
    'JPY': '¥',
    'USD': '\$',
    'EUR': '€',
    'CNY': '¥',
    'TWD': 'NT\$',
    'GBP': '£',
  };

  static const Map<String, String> koreanNames = {
    'KRW': '원',
    'JPY': '엔',
    'USD': '달러',
    'EUR': '유로',
    'CNY': '위안',
    'TWD': '대만 달러',
    'GBP': '파운드',
  };

  static String symbol(String currency) => _symbols[currency] ?? currency;

  /// 1 target 을 base 로 환산한 값. 환율 정보가 없으면 null.
  static double? baseValuePerTarget({
    required String base,
    required String target,
    required Map<String, double>? rates,
  }) {
    if (target == base) return 1;
    final r = rates?[target];
    if (r == null || !r.isFinite || r <= 0) return null;
    final inverse = 1 / r;
    return inverse.isFinite ? inverse : null;
  }

  /// A rate table uses [ratesBaseCurrency] as its common base and stores
  /// `1 ratesBaseCurrency = rates[currency] currency`.
  static double? tryConvert({
    required double amount,
    required String fromCurrency,
    required String toCurrency,
    required String ratesBaseCurrency,
    required Map<String, double>? rates,
  }) {
    if (!amount.isFinite) return null;
    if (fromCurrency == toCurrency) return amount;
    final fromRate =
        fromCurrency == ratesBaseCurrency ? 1.0 : rates?[fromCurrency];
    final toRate = toCurrency == ratesBaseCurrency ? 1.0 : rates?[toCurrency];
    if (fromRate == null ||
        toRate == null ||
        !fromRate.isFinite ||
        !toRate.isFinite ||
        fromRate <= 0 ||
        toRate <= 0) {
      return null;
    }
    final converted = amount * toRate / fromRate;
    if (!converted.isFinite) return null;
    if (toCurrency == 'KRW') {
      // Legacy callers format this double directly. A binary product can
      // overshoot an exact integer (0.1 * 0.2 / 0.02); keep fractions raw.
      final upper = FxQuote.krwCeiling(
        amount: amount.toString(),
        sourceRate: fromRate,
        krwRate: toRate,
      );
      if (upper != null && converted > upper.toDouble()) {
        return upper.toDouble();
      }
    }
    return converted;
  }

  /// target 통화 금액을 base 통화로 환산. 환율이 없거나 유효하지 않으면 null.
  static double? tryConvertToBase({
    required double amount,
    required String fromCurrency,
    required String base,
    required Map<String, double>? rates,
  }) {
    return tryConvert(
      amount: amount,
      fromCurrency: fromCurrency,
      toCurrency: base,
      ratesBaseCurrency: base,
      rates: rates,
    );
  }

  /// Legacy conversion contract. New display code must use
  /// [tryConvertToBase] so missing FX is never presented as a rate of 1.
  static double convertToBase({
    required double amount,
    required String fromCurrency,
    required String base,
    required Map<String, double>? rates,
  }) =>
      tryConvertToBase(
        amount: amount,
        fromCurrency: fromCurrency,
        base: base,
        rates: rates,
      ) ??
      amount;

  /// [target] is the left-hand currency; the rate table is based on [base].
  static String formatRate({
    required String base,
    required String target,
    required Map<String, double>? rates,
  }) {
    final unit = FxQuote.unit(target, base);
    if (base == 'KRW') {
      final rate = target == base ? 1.0 : rates?[target];
      if (rate == null) return '';
      final won = FxQuote.krwCeiling(
        amount: '$unit',
        sourceRate: rate,
        krwRate: 1,
      );
      return won == null ? '' : '$unit $target = ${formatWon(won)}';
    }
    final perUnit = baseValuePerTarget(
      base: base,
      target: target,
      rates: rates,
    );
    if (perUnit == null || !(perUnit * unit).isFinite) return '';
    return '$unit $target = ${formatAmount(perUnit * unit, base)}';
  }

  static String formatAmountWithCode(double amount, String currency) =>
      currency == 'KRW'
          ? _roundedWon(amount, withCode: true)
          : '$currency ${formatAmount(amount, currency)}';

  static String _roundedWon(double amount, {required bool withCode}) {
    final won = FxQuote.krwCeiling(
      amount: amount.toString(),
      sourceRate: 1,
      krwRate: 1,
    );
    return won == null ? 'KRW 환산 정보 없음' : formatWon(won, withCode: withCode);
  }

  static String formatWon(BigInt won, {bool withCode = false}) {
    final digits = won.abs().toString();
    final result = StringBuffer(withCode ? 'KRW ' : '');
    if (won.isNegative) result.write('-');
    if (!withCode) result.write('₩');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) result.write(',');
      result.write(digits[i]);
    }
    return result.toString();
  }

  static String groupIntegerDigits(String digits) =>
      digits.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

  /// Ceiling is a KRW display rule, not a change to stored minor units.
  static String formatAmount(double amount, String currency) {
    if (!amount.isFinite) return '$currency 환산 정보 없음';
    if (currency == 'KRW') return _roundedWon(amount, withCode: false);
    final noDecimal = currency == 'JPY';
    final rounded =
        noDecimal
            ? BigInt.from(amount.roundToDouble())
            : FxQuote.cents(amount.toString())!;
    final digits = rounded.abs().toString().padLeft(noDecimal ? 1 : 3, '0');
    final point = digits.length - (noDecimal ? 0 : 2);
    final intPart = groupIntegerDigits(digits.substring(0, point));
    final body = noDecimal ? intPart : '$intPart.${digits.substring(point)}';
    final sign = rounded.isNegative ? '-' : '';
    return '$sign${symbol(currency)}$body';
  }
}
