import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_summary_card.dart';

void main() {
  String quote(String source, double rate, [String base = 'KRW']) =>
      CurrencyUtil.formatRate(
        base: base,
        target: source,
        rates: {source: rate},
      );

  test('quote size follows the source currency across the old threshold', () {
    expect(quote('JPY', 0.05), '100 JPY = ₩2,000');
    expect(quote('JPY', 0.2), '100 JPY = ₩500');
    expect(quote('USD', 2, 'EUR'), '1 USD = €0.50');
    expect(quote('JPY', 1, 'JPY'), '1 JPY = ¥1');
    expect(quote('JPY', 0.10752), '100 JPY = ₩931');
  });

  test('invalid rates are not prices', () {
    for (final rate in [-1.0, 0.0, double.nan, double.infinity]) {
      expect(quote('USD', rate), isEmpty);
    }
  });

  testWidgets('summary keeps confirmed USD and ceilings only the estimate', (
    tester,
  ) async {
    final minor = BigInt.from(1025);
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: TripCurrencySummaryCard(
            summary: TripCurrencySummary(
              baseCurrency: 'USD',
              confirmedTotalMinor: minor,
              draftCount: BigInt.zero,
              isComplete: true,
            ),
            baseExponent: 2,
            legacyOrMissingShareCount: 0,
            displayCurrency: 'KRW',
            ratesBaseCurrency: 'USD',
            displayRates: const {'KRW': 1300.5},
          ),
        ),
      ),
    );
    expect(find.text('USD 10.25'), findsOneWidget);
    expect(find.text('약 ₩13,331'), findsOneWidget);
    expect(
      MoneyMinor.convert(
        originalMinor: minor,
        originalExponent: 2,
        baseExponent: 0,
        rate: DecimalRate.parse('1300.5'),
      ),
      BigInt.from(13330),
    );
  });

  test('minor amounts beyond double precision keep all digits', () {
    final display = ApproximateCurrencyDisplay.resolve(
      originalAmountMinor: BigInt.parse('9223372036854775807'),
      originalExponent: 4,
      originalCurrency: 'USD',
      displayCurrency: 'KRW',
      ratesBaseCurrency: 'USD',
      rates: const {'KRW': 10000},
    );
    expect(display.label, '약 ₩9,223,372,036,854,775,807');
  });

  test('legacy formatting ceilings KRW but keeps other rounding', () {
    expect(CurrencyUtil.formatAmount(3255.035, 'KRW'), '₩3,256');
    expect(CurrencyUtil.formatAmount(-1.9, 'KRW'), '-₩1');
    expect(CurrencyUtil.formatAmount(1.1, 'JPY'), '¥1');
    expect(CurrencyUtil.formatAmount(1.234, 'USD'), r'$1.23');
    // 1.005 * 100 is 100.49999999999999 in a double.
    expect(CurrencyUtil.formatAmount(1.005, 'USD'), r'$1.01');
    expect(CurrencyUtil.formatAmount(-1.005, 'USD'), r'-$1.01');
    expect(CurrencyUtil.formatAmount(-0.004, 'USD'), r'$0.00');
    expect(CurrencyUtil.formatAmount(1234567.895, 'USD'), r'$1,234,567.90');
  });

  test('cross rates preserve integers and unrounded conversion contracts', () {
    double? converted(double value) => CurrencyUtil.tryConvert(
      amount: value,
      fromCurrency: 'CNY',
      toCurrency: 'KRW',
      ratesBaseCurrency: 'USD',
      rates: const {'CNY': 0.02, 'KRW': 0.2},
    );
    expect(CurrencyUtil.formatAmount(converted(0.1)!, 'KRW'), '₩1');
    expect(converted(0.125), 1.25);
    expect(converted(double.infinity), isNull);
  });

  test('major inputs use current rates, including invalidation and signs', () {
    String label(double amount, double? rate) =>
        ApproximateCurrencyDisplay.fromMajor(
          originalAmount: amount,
          originalCurrency: 'JPY',
          displayCurrency: 'KRW',
          ratesBaseCurrency: 'USD',
          rates: {'JPY': 100, if (rate != null) 'KRW': rate},
        ).label;
    expect(label(350, 930.01), '약 ₩3,256');
    expect(label(350, null), 'KRW 환산 정보 없음');
    expect(label(350, double.nan), 'KRW 환산 정보 없음');
    expect(label(-350, 930.01), '약 -₩3,255');
    expect(label(1e-100, 1e-300), '약 ₩1');
    expect(label(0, 930.01), '약 ₩0');
    expect(label(double.infinity, 930.01), 'KRW 환산 정보 없음');
    expect(
      ApproximateCurrencyDisplay.fromKnownMinor(
        amountMinor: BigInt.parse('9007199254740993'),
        exponent: 0,
        currency: 'KRW',
      ).label,
      '약 ₩9,007,199,254,740,993',
    );
  });
}
