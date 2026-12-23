import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/fx_quote.dart';

void main() {
  test('only Korean hundred-unit sources shift, never identities', () {
    for (final code in ['JPY', 'IDR', 'VND', 'KHR']) {
      expect(FxQuote.unit(code, 'USD'), 100);
      expect(FxQuote.unit('USD', code), 1);
      expect(FxQuote.unit(code, code), 1);
      expect(FxQuote.toQuote('1.00', code, code), '1.00');
      expect(FxQuote.toQuote('9.3001', code, 'KRW'), '930.01');
      expect(FxQuote.toPerUnit('930.01', code, 'KRW'), '9.3001');
    }
    for (final code in ['USD', 'EUR', 'CNY', 'THB', 'KRW', 'KWD']) {
      expect(FxQuote.unit(code, 'JPY'), 1);
      expect(FxQuote.toPerUnit('0.0100', code, 'JPY'), '0.0100');
    }
  });

  test('exact decimal shifts preserve significant digits and empty input', () {
    for (final value in [
      '',
      '0',
      '0.00000000000000000001',
      '9007199254740993.21',
    ]) {
      final quote = FxQuote.toQuote(value, 'JPY', 'USD');
      expect(FxQuote.toPerUnit(quote, 'JPY', 'USD'), value);
    }
    expect(FxQuote.toPerUnit('1', 'JPY', 'KRW'), '0.01');
    expect(FxQuote.toPerUnit('10', 'JPY', 'KRW'), '0.1');
    expect(FxQuote.toQuote('10.2', 'JPY', 'KRW'), '1020');
    for (final bad in ['NaN', '1..2', '1,000', '1e2', '-1', '0xFF']) {
      expect(() => FxQuote.toPerUnit(bad, 'JPY', 'KRW'), throwsFormatException);
      expect(() => FxQuote.toQuote(bad, 'JPY', 'KRW'), throwsFormatException);
    }
  });

  BigInt? won(String amount, double rate, [double source = 1]) =>
      FxQuote.krwCeiling(amount: amount, sourceRate: source, krwRate: rate);

  test('quote ceiling is not reused for principal or inverse conversion', () {
    expect(won('100', 9.3001), BigInt.from(931));
    expect(won('350', 9.3001), BigInt.from(3256));
    expect(won('350', 930.01, 100), BigInt.from(3256));
    expect(won('10.25', 1300.5), BigInt.from(13331));
    expect(won('0.1', 0.2, 0.02), BigInt.one);
    expect(won('1.00000000000000001', 1), BigInt.two);
    expect(won('-0.01', 1), BigInt.zero);
    expect(won('-350', 9.3001), BigInt.from(-3255));
    expect(won('0', 1), BigInt.zero);
    expect(won('1e-300', 1e-300), BigInt.one);
    expect(won('1e300', 1e300), BigInt.from(10).pow(600));
  });

  test('unsafe input and unavailable rates never become estimates', () {
    for (final rate in [double.nan, double.infinity, 0.0, -1.0]) {
      expect(won('1', rate), isNull);
      expect(won('1', 1, rate), isNull);
    }
    for (final amount in [
      '',
      ' ',
      '.',
      '1/2',
      'NaN',
      '1e999999999',
      '1;exit',
    ]) {
      expect(won(amount, 1), isNull);
    }
  });
}
