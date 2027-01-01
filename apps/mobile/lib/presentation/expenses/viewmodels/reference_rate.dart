import 'dart:math' as math;

import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';

/// 홈이 받아 둔 환율을 출처와 때까지 갖춘 기준 환율로 바꾼다.
/// 받지 못했으면 `null`이고, 그때는 환율 없이 저장한다.
FxSnapshot? referenceRate({
  required String currency,
  required String base,
  required String ratesBase,
  required Map<String, double>? rates,
  required DateTime? quotedAt,
  required DateTime? fetchedAt,
}) {
  if (rates == null ||
      quotedAt == null ||
      fetchedAt == null ||
      currency == base) {
    return null;
  }
  final source = ratesBase == currency ? 1.0 : rates[currency];
  final target = ratesBase == base ? 1.0 : rates[base];
  if (source == null || target == null || source <= 0 || target <= 0) {
    return null;
  }
  final quote = target / source * FxQuote.unit(currency, base);
  if (!quote.isFinite || quote <= 0) return null;
  // 유효 숫자 다섯 자리. 1보다 훨씬 작은 환율도 금액이 눈에 띄게 어긋나지 않는다.
  final decimals = (4 - (math.log(quote) / math.ln10).floor()).clamp(2, 10);
  final text = quote
      .toStringAsFixed(decimals)
      .replaceFirst(RegExp(r'\.?0+$'), '');
  if (text == '0') return null;
  return FxSnapshot.reference(
    rate: FxQuote.toPerUnit(text, currency, base),
    provider: 'ExchangeRate-API',
    quotedAt: quotedAt,
    rateDate: quotedAt.toUtc().toIso8601String().substring(0, 10),
    fetchedAt: fetchedAt,
  );
}

/// 적은 금액을 기준 통화로 바꾼 값. 아직 읽을 수 없는 입력이면 `null`이다.
BigInt? convertedMinor({
  required String amount,
  required FxSnapshot? fx,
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
    if (fx == null) return null;
    return MoneyMinor.convert(
      originalMinor: minor,
      originalExponent: from,
      baseExponent: to,
      rate: DecimalRate.parse(fx.rate),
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

/// `1월 1일 환율 100엔 = 941.1원`
String rateLine(FxSnapshot fx, String currency, String base) {
  final day = DateTime.parse(fx.rateDate!);
  return '${day.month}월 ${day.day}일 환율 '
      '${FxQuote.unit(currency, base)}${unitWord(currency)} = '
      '${FxQuote.toQuote(fx.rate, currency, base)}${unitWord(base)}';
}

String baseMoney(BigInt minor, String base, int exponent) {
  final parts = MoneyMinor.format(minor, exponent: exponent).split('.');
  parts.first = CurrencyUtil.groupIntegerDigits(parts.first);
  return '${parts.join('.')}${unitWord(base)}';
}
