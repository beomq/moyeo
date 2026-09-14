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

  static String symbol(String currency) => _symbols[currency] ?? currency;

  /// 1 target 을 base 로 환산한 값. 환율 정보가 없으면 null.
  static double? baseValuePerTarget({
    required String base,
    required String target,
    required Map<String, double>? rates,
  }) {
    if (target == base) return 1;
    final r = rates?[target];
    if (r == null || r == 0) return null;
    return 1 / r;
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
    return converted.isFinite ? converted : null;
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

  /// "1 JPY = 9.8 ₩" 또는 소액 통화는 "100 JPY = 980 ₩" 형식의 환율 표시 문자열.
  /// 1 target 의 base 환산값이 10 미만이면 100단위(엔·동 등 관례)로 표기한다.
  static String formatRate({
    required String base,
    required String target,
    required Map<String, double>? rates,
  }) {
    final perUnit = baseValuePerTarget(
      base: base,
      target: target,
      rates: rates,
    );
    if (perUnit == null) return '';
    final use100 = perUnit < 10;
    final unitLabel = use100 ? '100' : '1';
    final converted = perUnit * (use100 ? 100 : 1);
    return '$unitLabel $target = ${formatAmount(converted, base)}';
  }

  static String formatAmountWithCode(double amount, String currency) =>
      '$currency ${formatAmount(amount, currency)}';

  /// 천 단위 콤마 + 통화 기호. base가 KRW/JPY면 정수, 그 외엔 소수 2자리.
  static String formatAmount(double amount, String currency) {
    final noDecimal = currency == 'KRW' || currency == 'JPY';
    final rounded =
        noDecimal
            ? amount.roundToDouble()
            : (amount * 100).roundToDouble() / 100;
    final parts = rounded.abs().toStringAsFixed(noDecimal ? 0 : 2).split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );
    final body = parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
    final sign = rounded < 0 ? '-' : '';
    return '$sign${symbol(currency)}$body';
  }
}
