import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';

/// 홈이 이미 받아 둔 오늘 환율을 입력 칸이 쓰는 모양(100엔당 원)으로 바꾼다.
/// 받지 못했으면 `null`이고, 그때는 지금처럼 직접 넣는다.
String? todayQuote({
  required String currency,
  required String base,
  required String ratesBase,
  required Map<String, double>? rates,
}) {
  if (rates == null || currency == base) return null;
  final source = ratesBase == currency ? 1.0 : rates[currency];
  final target = ratesBase == base ? 1.0 : rates[base];
  if (source == null || target == null || source <= 0 || target <= 0) {
    return null;
  }
  final quote = target / source * FxQuote.unit(currency, base);
  if (!quote.isFinite || quote <= 0) return null;
  return quote
      .toStringAsFixed(quote < 1 ? 6 : 2)
      .replaceFirst(RegExp(r'\.?0+$'), '');
}

/// 적은 금액을 기준 통화로 바꾼 값. 아직 읽을 수 없는 입력이면 `null`이다.
BigInt? convertedMinor({
  required String amount,
  required String quote,
  required String currency,
  required String base,
  required Iterable<CurrencyCatalogEntry> catalog,
}) {
  int? exponent(String code) =>
      catalog.where((entry) => entry.code == code).firstOrNull?.exponent;
  final from = exponent(currency), to = exponent(base);
  if (from == null || to == null) return null;
  try {
    final minor = MoneyMinor.parse(amount.trim(), exponent: from);
    if (currency == base) return minor;
    return MoneyMinor.convert(
      originalMinor: minor,
      originalExponent: from,
      baseExponent: to,
      rate: DecimalRate.parse(FxQuote.toPerUnit(quote.trim(), currency, base)),
    );
  } on FormatException {
    return null;
  }
}

/// 돈의 단위를 말로. 모르는 통화는 코드를 그대로 쓴다.
String unitWord(String currency) => switch (currency) {
  'KRW' => '원',
  'JPY' => '엔',
  _ => ' $currency',
};

/// `100엔 = 941.1원`
String quoteLine(String quote, String currency, String base) =>
    '${FxQuote.unit(currency, base)}${unitWord(currency)} = $quote${unitWord(base)}';

String baseMoney(BigInt minor, String base, int exponent) {
  final parts = MoneyMinor.format(minor, exponent: exponent).split('.');
  parts.first = CurrencyUtil.groupIntegerDigits(parts.first);
  return '${parts.join('.')}${unitWord(base)}';
}
