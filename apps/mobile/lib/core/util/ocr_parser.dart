class ReceiptOcrCandidates {
  final String? storeName;
  final String? date;
  final double? totalAmount;
  final String text;

  ReceiptOcrCandidates({
    this.storeName,
    this.date,
    this.totalAmount,
    required this.text,
  });
}

class OcrParser {
  static const List<String> totalKeywords = [
    "합계",
    "총액",
    "결제금액",
    "total",
    "amount",
    "合計",
    "税込",
    "お会計",
  ];

  static List<String> _normalizedLines(String text) {
    return text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  static String? _parseDateCandidate(String text) {
    final regExp = RegExp(
      r'(20\d{2})[-/.년年\s]*(\d{1,2})[-/.월月\s]*(\d{1,2})',
      unicode: true,
    );
    final match = regExp.firstMatch(text);
    if (match == null) return null;

    final year = match.group(1);
    final month = match.group(2)?.padLeft(2, '0');
    final day = match.group(3)?.padLeft(2, '0');

    if (year == null || month == null || day == null) return null;
    return '$year-$month-$day';
  }

  static double? _parseMoneyValue(String text) {
    final regExp = RegExp(
      r'(?:₩|¥|円|KRW|JPY)?\s*([0-9]{1,3}(?:[,，][0-9]{3})+|[0-9]+)(?:\.\d{1,2})?',
      caseSensitive: false,
      unicode: true,
    );
    final matches = regExp.allMatches(text);
    if (matches.isEmpty) return null;

    double maxVal = -1.0;
    for (final match in matches) {
      final valueStr = match.group(1);
      if (valueStr != null) {
        final sanitized = valueStr.replaceAll(RegExp(r'[,，]'), '');
        final val = double.tryParse(sanitized);
        if (val != null && val > 0) {
          if (val > maxVal) {
            maxVal = val;
          }
        }
      }
    }
    return maxVal == -1.0 ? null : maxVal;
  }

  static double? _parseTotalAmount(List<String> lines) {
    for (final line in lines) {
      final lower = line.toLowerCase();
      final hasKeyword = totalKeywords.any(
        (kw) => lower.contains(kw.toLowerCase()),
      );
      if (hasKeyword) {
        final val = _parseMoneyValue(line);
        if (val != null) {
          return val;
        }
      }
    }

    // fallback: filter out lines with date, and find max money in rest
    final nonDateLines = lines
        .where((line) => _parseDateCandidate(line) == null)
        .join('\n');
    return _parseMoneyValue(nonDateLines);
  }

  static String? _parseStoreName(List<String> lines) {
    for (final line in lines) {
      if (_parseDateCandidate(line) == null && _parseMoneyValue(line) == null) {
        return line;
      }
    }
    return null;
  }

  static ReceiptOcrCandidates parseReceiptOcrText(String text) {
    final lines = _normalizedLines(text);
    return ReceiptOcrCandidates(
      storeName: _parseStoreName(lines),
      date: _parseDateCandidate(text),
      totalAmount: _parseTotalAmount(lines),
      text: text,
    );
  }
}
