/// Display conventions only. Stored FX is always per one source unit.
abstract final class FxQuote {
  static const _hundreds = {'JPY', 'IDR', 'VND', 'KHR'};

  static int unit(String source, String target) =>
      source != target && _hundreds.contains(source) ? 100 : 1;

  static String toQuote(String perUnit, String source, String target) =>
      unit(source, target) == 1 ? perUnit : _shift(perUnit, 2);

  static String toPerUnit(String quoted, String source, String target) =>
      unit(source, target) == 1 ? quoted : _shift(quoted, -2);

  static String _shift(String text, int places) {
    if (text.trim().isEmpty) return text;
    if (text.length > 4096 || !RegExp(r'^\d+(?:\.\d+)?$').hasMatch(text)) {
      throw const FormatException('Invalid decimal FX quote');
    }
    final parts = text.split('.');
    final digits = parts.join();
    final point = parts.first.length + places;
    if (point >= digits.length) {
      return BigInt.parse(digits.padRight(point, '0')).toString();
    }
    final whole =
        point <= 0 ? BigInt.zero : BigInt.parse(digits.substring(0, point));
    final fraction =
        point < 0
            ? digits.padLeft(digits.length - point, '0')
            : digits.substring(point);
    final trimmed = fraction.replaceFirst(RegExp(r'0+$'), '');
    return trimmed.isEmpty ? '$whole' : '$whole.$trimmed';
  }

  /// Ceiling of the principal at the unrounded cross rate, never the quote.
  static BigInt? krwCeiling({
    required String amount,
    required double sourceRate,
    required double krwRate,
  }) {
    final value = _convert(_Decimal.parse(amount), sourceRate, krwRate);
    if (value == null) return null;
    final (numerator, denominator) = value;
    // ~/ truncates toward zero, already the ceiling for negative values.
    final quotient = numerator ~/ denominator;
    return numerator > BigInt.zero &&
            numerator.remainder(denominator) != BigInt.zero
        ? quotient + BigInt.one
        : quotient;
  }

  /// Half away from zero on the decimal as written. In a double, 1.005 * 100
  /// is 100.49999999999999.
  static BigInt? cents(String amount) => roundedMinor(amount, exponent: 2);

  static BigInt? roundedMinor(String amount, {required int exponent}) {
    final scale = const <double>[1, 10, 100, 1000, 10000][exponent];
    final value = _convert(_Decimal.parse(amount), 1, scale);
    if (value == null) return null;
    final (numerator, denominator) = value;
    final half = numerator.isNegative ? -denominator : denominator;
    return (numerator * BigInt.two + half) ~/ (denominator * BigInt.two);
  }

  static (BigInt, BigInt)? _convert(
    _Decimal? principal,
    double sourceRate,
    double targetRate,
  ) {
    if (!sourceRate.isFinite ||
        !targetRate.isFinite ||
        sourceRate <= 0 ||
        targetRate <= 0) {
      return null;
    }
    if (principal == null) return null;
    final source = _Decimal.parse(sourceRate.toString())!;
    final target = _Decimal.parse(targetRate.toString())!;
    var numerator = principal.coefficient * target.coefficient;
    var denominator = source.coefficient;
    final power = principal.power + target.power - source.power;
    if (power >= 0) {
      numerator *= BigInt.from(10).pow(power);
    } else {
      denominator *= BigInt.from(10).pow(-power);
    }
    return (numerator, denominator);
  }
}

/// Totals keep the exact fraction until display. Combine like rates first so
/// that the number of divisions depends on currencies, not on expense count.
final class FxTotal {
  final _amounts = <({double source, double target}), _Decimal>{};

  void add(double amount, {required double sourceRate, double targetRate = 1}) {
    final key = (source: sourceRate, target: targetRate);
    // Avoid decimal parsing for exactly representable integer amounts.
    const exactIntegerLimit = 9007199254740992; // 2^53
    final value =
        amount.abs() < exactIntegerLimit && amount.truncateToDouble() == amount
            ? _Decimal(BigInt.from(amount), 0)
            : _Decimal.parse(amount.toString());
    if (value == null) throw const FormatException('Invalid FX amount');
    _amounts.update(key, (sum) => sum + value, ifAbsent: () => value);
  }

  void addAll(FxTotal other) {
    other._amounts.forEach((key, value) {
      _amounts.update(key, (sum) => sum + value, ifAbsent: () => value);
    });
  }

  double get amount {
    var numerator = BigInt.zero;
    var denominator = BigInt.one;
    for (final entry in _amounts.entries) {
      final rate = entry.key;
      final value = FxQuote._convert(entry.value, rate.source, rate.target);
      if (value == null) throw const FormatException('Invalid FX rate');
      final (n, d) = value;
      final common = denominator.gcd(d);
      final scale = d ~/ common;
      numerator = numerator * scale + n * (denominator ~/ common);
      denominator *= scale;
    }
    final common = numerator.gcd(denominator);
    numerator ~/= common;
    denominator ~/= common;
    // Both are exact in a double: one division rounds once, to the nearest.
    if (numerator.bitLength <= 53 && denominator.bitLength <= 53) {
      return numerator / denominator;
    }
    // BigInt / converts each operand to double. Split off whole units first
    // so an exact integer stays exact, even with a very large denominator.
    final whole = numerator ~/ denominator;
    final remainder = numerator.remainder(denominator);
    if (remainder == BigInt.zero) return whole.toDouble();
    final shift = (denominator.bitLength - 1023).clamp(
      0,
      denominator.bitLength,
    );
    return whole.toDouble() + (remainder >> shift) / (denominator >> shift);
  }
}

/// coefficient × 10^power, including shortest-decimal double exponents.
class _Decimal {
  const _Decimal(this.coefficient, this.power);

  final BigInt coefficient;
  final int power;

  _Decimal operator +(_Decimal other) {
    if (power == other.power) {
      return _Decimal(coefficient + other.coefficient, power);
    }
    if (power < other.power) return other + this;
    final scale = BigInt.from(10).pow(power - other.power);
    return _Decimal(coefficient * scale + other.coefficient, other.power);
  }

  static final _pattern = RegExp(r'^(-?\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$');

  static _Decimal? parse(String value) {
    if (value.length > 4096) return null;
    final match = _pattern.firstMatch(value);
    if (match == null) return null;
    final exponent = int.tryParse(match[3] ?? '0');
    if (exponent == null || exponent < -4096 || exponent > 4096) return null;
    final fraction = match[2] ?? '';
    return _Decimal(
      BigInt.parse('${match[1]}$fraction'),
      exponent - fraction.length,
    );
  }
}
