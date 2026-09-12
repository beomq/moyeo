import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/money_minor.dart';

void main() {
  group('minor-unit decimal boundary', () {
    test('supports catalog exponents zero through four exactly', () {
      expect(MoneyMinor.parse('490000', exponent: 0), BigInt.from(490000));
      expect(MoneyMinor.parse('10.25', exponent: 2), BigInt.from(1025));
      expect(MoneyMinor.parse('0.001', exponent: 3), BigInt.one);
      expect(MoneyMinor.parse('1.2345', exponent: 4), BigInt.from(12345));
      expect(MoneyMinor.format(BigInt.one, exponent: 3), '0.001');
    });

    test('rejects implicit rounding and unsupported exponents', () {
      expect(
        () => MoneyMinor.parse('0.001', exponent: 2),
        throwsFormatException,
      );
      expect(() => MoneyMinor.parse('1', exponent: 5), throwsRangeError);
      expect(() => MoneyMinor.parse('NaN', exponent: 2), throwsFormatException);
    });
  });

  group('rational FX and deterministic splitting', () {
    test('converts the contract fixtures without double math', () {
      final rates = ['1600', '1500', '1800'];
      final converted = rates
          .map(
            (rate) => MoneyMinor.convert(
              originalMinor: BigInt.from(10000),
              originalExponent: 2,
              baseExponent: 0,
              rate: DecimalRate.parse(rate),
            ),
          )
          .toList();

      expect(converted, [
        BigInt.from(160000),
        BigInt.from(150000),
        BigInt.from(180000),
      ]);
      expect(
        converted.fold(BigInt.zero, (sum, amount) => sum + amount),
        BigInt.from(490000),
      );
      expect(
        MoneyMinor.convert(
          originalMinor: MoneyMinor.parse('0.001', exponent: 3),
          originalExponent: 3,
          baseExponent: 3,
          rate: DecimalRate.parse('1'),
        ),
        BigInt.one,
      );
      expect(DecimalRate.parse('1.000000000000').isOne, isTrue);
      expect(() => DecimalRate.parse('0'), throwsFormatException);
    });

    test('splits the exact 490000 total by UUID lexical order', () {
      final split = MoneyMinor.equalSplit(
        BigInt.from(490000),
        const ['00000000-0000-0000-0000-000000000003',
          '00000000-0000-0000-0000-000000000001',
          '00000000-0000-0000-0000-000000000002'],
      );

      expect(split.values.toList(), [
        BigInt.from(163334),
        BigInt.from(163333),
        BigInt.from(163333),
      ]);
      expect(split.keys.toList(), [
        '00000000-0000-0000-0000-000000000001',
        '00000000-0000-0000-0000-000000000002',
        '00000000-0000-0000-0000-000000000003',
      ]);

      final ids = split.keys.toList();
      final expenseSplits = [160000, 150000, 180000]
          .map((amount) => MoneyMinor.equalSplit(BigInt.from(amount), ids))
          .toList();
      expect(
        ids.map(
          (id) => expenseSplits.fold(
            BigInt.zero,
            (sum, expense) => sum + expense[id]!,
          ),
        ),
        [BigInt.from(163334), BigInt.from(163333), BigInt.from(163333)],
      );
    });
  });
}
