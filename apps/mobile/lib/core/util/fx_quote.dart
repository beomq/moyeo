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
    if (!sourceRate.isFinite ||
        !krwRate.isFinite ||
        sourceRate <= 0 ||
        krwRate <= 0) {
      return null;
    }
    final principal = _Decimal.parse(amount);
    if (principal == null) return null;
    final source = _Decimal.parse(sourceRate.toString())!;
    final won = _Decimal.parse(krwRate.toString())!;
    var numerator = principal.coefficient * won.coefficient;
    var denominator = source.coefficient;
    final power = principal.power + won.power - source.power;
    if (power >= 0) {
      numerator *= BigInt.from(10).pow(power);
    } else {
      denominator *= BigInt.from(10).pow(-power);
    }
    // ~/ truncates toward zero, already the ceiling for negative values.
    final quotient = numerator ~/ denominator;
    return numerator > BigInt.zero &&
            numerator.remainder(denominator) != BigInt.zero
        ? quotient + BigInt.one
        : quotient;
  }
}

/// coefficient × 10^power, including shortest-decimal double exponents.
class _Decimal {
  const _Decimal(this.coefficient, this.power);

  final BigInt coefficient;
  final int power;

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
