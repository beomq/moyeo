/// An exact positive decimal represented as a rational number.
///
/// The original decimal text is retained for RPC provenance while arithmetic
/// uses [BigInt] only.
class DecimalRate {
  DecimalRate._(this.source, this.numerator, this.denominator);

  factory DecimalRate.parse(String source) {
    final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(source);
    if (match == null) {
      throw FormatException('Invalid decimal FX rate', source);
    }
    final fraction = match.group(2) ?? '';
    final denominator = _pow10(fraction.length);
    final numerator = BigInt.parse('${match.group(1)}$fraction');
    if (numerator <= BigInt.zero) {
      throw FormatException('FX rate must be greater than zero', source);
    }
    return DecimalRate._(source, numerator, denominator);
  }

  final String source;
  final BigInt numerator;
  final BigInt denominator;

  bool get isOne => numerator == denominator;
}

/// Pure decimal/minor-unit operations for currency exponents 0 through 4.
abstract final class MoneyMinor {
  static BigInt parse(String decimal, {required int exponent}) {
    _checkExponent(exponent);
    final match = RegExp(r'^(-?)(\d+)(?:\.(\d+))?$').firstMatch(decimal);
    if (match == null) {
      throw FormatException('Invalid decimal money amount', decimal);
    }
    final fraction = match.group(3) ?? '';
    if (fraction.length > exponent) {
      throw FormatException(
        'Amount has more fractional digits than its currency exponent',
        decimal,
      );
    }
    final paddedFraction = fraction.padRight(exponent, '0');
    final magnitude = BigInt.parse('${match.group(2)}$paddedFraction');
    return match.group(1) == '-' ? -magnitude : magnitude;
  }

  static String format(BigInt minor, {required int exponent}) {
    _checkExponent(exponent);
    final negative = minor.isNegative;
    final digits = minor.abs().toString().padLeft(exponent + 1, '0');
    final value = exponent == 0
        ? digits
        : '${digits.substring(0, digits.length - exponent)}.'
            '${digits.substring(digits.length - exponent)}';
    return negative ? '-$value' : value;
  }

  /// Converts minor units using round-half-up, matching PostgreSQL `round`
  /// for the backend's non-negative expense domain.
  static BigInt convert({
    required BigInt originalMinor,
    required int originalExponent,
    required int baseExponent,
    required DecimalRate rate,
  }) {
    _checkExponent(originalExponent);
    _checkExponent(baseExponent);
    if (originalMinor.isNegative) {
      throw ArgumentError.value(originalMinor, 'originalMinor', 'is negative');
    }

    var numerator = originalMinor * rate.numerator;
    var denominator = rate.denominator;
    final exponentDelta = baseExponent - originalExponent;
    if (exponentDelta >= 0) {
      numerator *= _pow10(exponentDelta);
    } else {
      denominator *= _pow10(-exponentDelta);
    }
    final quotient = numerator ~/ denominator;
    final remainder = numerator.remainder(denominator);
    return remainder * BigInt.two >= denominator
        ? quotient + BigInt.one
        : quotient;
  }

  /// Returns shares in canonical UUID string order, assigning any remainder
  /// one minor unit at a time from the smallest UUID.
  static Map<String, BigInt> equalSplit(
    BigInt totalMinor,
    Iterable<String> participantIds,
  ) {
    if (totalMinor.isNegative) {
      throw ArgumentError.value(totalMinor, 'totalMinor', 'is negative');
    }
    final sorted = participantIds.toList()..sort();
    if (sorted.isEmpty) {
      throw ArgumentError.value(participantIds, 'participantIds', 'is empty');
    }
    if (sorted.toSet().length != sorted.length) {
      throw ArgumentError.value(
        participantIds,
        'participantIds',
        'contains duplicates',
      );
    }

    final count = BigInt.from(sorted.length);
    final base = totalMinor ~/ count;
    var remainder = (totalMinor % count).toInt();
    final result = <String, BigInt>{};
    for (final id in sorted) {
      result[id] = base + (remainder-- > 0 ? BigInt.one : BigInt.zero);
    }
    return Map.unmodifiable(result);
  }

  static void _checkExponent(int exponent) {
    if (exponent < 0 || exponent > 4) {
      throw RangeError.range(exponent, 0, 4, 'exponent');
    }
  }
}

BigInt _pow10(int exponent) => BigInt.from(10).pow(exponent);
