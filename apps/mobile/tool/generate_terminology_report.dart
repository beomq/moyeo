import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Generates a terminology migration report from baseline and final audits.
///
/// Usage:
///   `dart run tool/generate_terminology_report.dart`
///     `--baseline-audit <path> --final-audit <path>`
///     `--rules <path> --oracle <path>`
///     `--format json|markdown`
///     `(--stdout | --expect <path>)`
Future<void> main(List<String> arguments) async {
  try {
    final request = _Request.parse(arguments);
    final output = request.generate();
    if (request.stdout) {
      stdout.write(output);
      return;
    }
    final expected = _readRegularFile(request.expectPath!);
    if (!_bytesEqual(utf8.encode(output), expected)) {
      throw const _ReportError(
        'Expected artifact bytes do not match the canonical report.',
      );
    }
  } on _ReportError catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

class _ReportError {
  const _ReportError(this.message);
  final String message;
}

class _Request {
  const _Request({
    required this.baselineAudit,
    required this.finalAudit,
    required this.rules,
    required this.oracle,
    required this.format,
    required this.stdout,
    required this.expectPath,
  });

  final String baselineAudit;
  final String finalAudit;
  final String rules;
  final String oracle;
  final String format;
  final bool stdout;
  final String? expectPath;

  static _Request parse(List<String> arguments) {
    String? baselineAudit;
    String? finalAudit;
    String? rules;
    String? oracle;
    String? format;
    var stdout = false;
    String? expectPath;
    for (var index = 0; index < arguments.length; index++) {
      final option = arguments[index];
      switch (option) {
        case '--baseline-audit':
          baselineAudit = _value(arguments, ++index, option);
        case '--final-audit':
          finalAudit = _value(arguments, ++index, option);
        case '--rules':
          rules = _value(arguments, ++index, option);
        case '--oracle':
          oracle = _value(arguments, ++index, option);
        case '--format':
          format = _value(arguments, ++index, option);
        case '--stdout':
          if (stdout) throw const _ReportError('Duplicate --stdout.');
          stdout = true;
        case '--expect':
          if (expectPath != null) {
            throw const _ReportError('Duplicate --expect.');
          }
          expectPath = _value(arguments, ++index, option);
        default:
          throw _ReportError('Unknown argument: $option');
      }
    }
    if (baselineAudit == null ||
        finalAudit == null ||
        rules == null ||
        oracle == null ||
        format == null) {
      throw const _ReportError(
        'Expected --baseline-audit, --final-audit, --rules, --oracle, '
        'and --format.',
      );
    }
    if (format != 'json' && format != 'markdown') {
      throw _ReportError('Unsupported format: $format');
    }
    if (stdout == (expectPath != null)) {
      throw const _ReportError(
        'Exactly one of --stdout or --expect is required.',
      );
    }
    return _Request(
      baselineAudit: baselineAudit,
      finalAudit: finalAudit,
      rules: rules,
      oracle: oracle,
      format: format,
      stdout: stdout,
      expectPath: expectPath,
    );
  }

  static String _value(List<String> arguments, int index, String option) {
    if (index >= arguments.length || arguments[index].isEmpty) {
      throw _ReportError('Missing value for $option.');
    }
    return arguments[index];
  }

  String generate() {
    final baselineBytes = _readRegularFile(baselineAudit);
    final finalBytes = _readRegularFile(finalAudit);
    final rulesBytes = _readRegularFile(rules);
    final oracleBytes = _readRegularFile(oracle);

    final baseline = _decodeMap(baselineBytes, 'baseline-audit');
    final final_ = _decodeMap(finalBytes, 'final-audit');
    final rulesValue = _decodeMap(rulesBytes, 'rules');
    final oracleValue = _decodeMap(oracleBytes, 'oracle');

    final oracleSha = sha256.convert(oracleBytes).toString();

    // Verify oracle binding.
    if (baseline['oracleSha256'] != oracleSha) {
      throw const _ReportError(
        'Baseline audit oracle SHA does not match the oracle file.',
      );
    }
    if (final_['oracleSha256'] != oracleSha) {
      throw const _ReportError(
        'Final audit oracle SHA does not match the oracle file.',
      );
    }
    if (rulesValue['oracleSha256'] != oracleSha) {
      throw const _ReportError(
        'Rules oracle SHA does not match the oracle file.',
      );
    }

    final baselineOccurrences =
        (baseline['occurrences'] as List).cast<Map<String, Object?>>();
    final finalOccurrences =
        (final_['occurrences'] as List).cast<Map<String, Object?>>();

    // Build the report data.
    final report = _buildReport(
      oracleSha,
      baselineOccurrences,
      finalOccurrences,
      oracleValue,
    );

    return switch (format) {
      'json' => '${_canonicalJson(report)}\n',
      'markdown' => _markdownReport(report),
      _ => throw _ReportError('Unsupported format: $format'),
    };
  }
}

Map<String, Object?> _buildReport(
  String oracleSha,
  List<Map<String, Object?>> baseline,
  List<Map<String, Object?>> final_,
  Map<String, Object?> oracle,
) {
  final forbiddenLiterals =
      (oracle['forbiddenLiterals'] as List).cast<String>();

  // Classify changes.
  final changed = <Map<String, Object?>>[];
  final retained = <Map<String, Object?>>[];
  final ambiguous = <Map<String, Object?>>[];

  // Group baseline by literal.
  final baselineByLiteral = <String, List<Map<String, Object?>>>{};
  for (final row in baseline) {
    final literal = row['literal'] as String;
    baselineByLiteral.putIfAbsent(literal, () => []).add(row);
  }

  // Group final by literal.
  final finalByLiteral = <String, List<Map<String, Object?>>>{};
  for (final row in final_) {
    final literal = row['literal'] as String;
    finalByLiteral.putIfAbsent(literal, () => []).add(row);
  }

  // Changed: baseline literals not in final (removed/replaced).
  for (final literal in baselineByLiteral.keys) {
    if (!finalByLiteral.containsKey(literal)) {
      final rows = baselineByLiteral[literal]!;
      changed.add(<String, Object?>{
        'literal': literal,
        'disposition': 'changed',
        'baselineCount': rows.length,
        'finalCount': 0,
        'paths': rows.map((r) => r['path']).toList()..sort(),
      });
    }
  }

  // Retained: literals in both baseline and final.
  for (final literal in finalByLiteral.keys) {
    final rows = finalByLiteral[literal]!;
    final disposition = rows.first['disposition'] as String? ?? 'retain';
    if (baselineByLiteral.containsKey(literal)) {
      retained.add(<String, Object?>{
        'literal': literal,
        'disposition': disposition,
        'baselineCount': baselineByLiteral[literal]!.length,
        'finalCount': rows.length,
        'paths': rows.map((r) => r['path']).toList()..sort(),
      });
    } else {
      // New in final (introduced by migration).
      changed.add(<String, Object?>{
        'literal': literal,
        'disposition': 'introduced',
        'baselineCount': 0,
        'finalCount': rows.length,
        'paths': rows.map((r) => r['path']).toList()..sort(),
      });
    }
  }

  // Forbidden verification: none should appear in final.
  final forbiddenInFinal = <String>[];
  for (final literal in forbiddenLiterals) {
    if (finalByLiteral.containsKey(literal)) {
      forbiddenInFinal.add(literal);
    }
  }

  changed.sort((a, b) =>
      (a['literal'] as String).compareTo(b['literal'] as String));
  retained.sort((a, b) =>
      (a['literal'] as String).compareTo(b['literal'] as String));

  return <String, Object?>{
    'schemaVersion': 1,
    'oracleSha256': oracleSha,
    'forbiddenClean': forbiddenInFinal.isEmpty,
    'forbiddenViolations': forbiddenInFinal,
    'changed': changed,
    'retained': retained,
    'ambiguous': ambiguous,
    'summary': <String, Object?>{
      'baselineLiteralCount': baselineByLiteral.length,
      'finalLiteralCount': finalByLiteral.length,
      'changedCount': changed.length,
      'retainedCount': retained.length,
      'forbiddenCount': forbiddenLiterals.length,
      'forbiddenViolations': forbiddenInFinal.length,
    },
  };
}

String _markdownReport(Map<String, Object?> report) {
  final buffer = StringBuffer();
  final summary = report['summary'] as Map<String, Object?>;
  final changed = (report['changed'] as List).cast<Map<String, Object?>>();
  final retained = (report['retained'] as List).cast<Map<String, Object?>>();
  final forbiddenClean = report['forbiddenClean'] as bool;

  buffer.writeln('# 용어 마이그레이션 보고서');
  buffer.writeln();
  buffer.writeln('- Oracle SHA: `${report['oracleSha256']}`');
  buffer.writeln('- 금지 용어 클린: ${forbiddenClean ? '예' : '아니오'}');
  buffer.writeln('- 변경: ${summary['changedCount']}개');
  buffer.writeln('- 유지: ${summary['retainedCount']}개');
  buffer.writeln();

  if (changed.isNotEmpty) {
    buffer.writeln('## 변경');
    buffer.writeln();
    buffer.writeln('| 용어 | 구분 | 최종 건수 | 경로 |');
    buffer.writeln('|------|------|-----------|------|');
    for (final row in changed) {
      final paths = (row['paths'] as List).join(', ');
      buffer.writeln(
        '| ${row['literal']} | ${row['disposition']} '
        '| ${row['finalCount']} | $paths |',
      );
    }
    buffer.writeln();
  }

  if (retained.isNotEmpty) {
    buffer.writeln('## 유지');
    buffer.writeln();
    buffer.writeln('| 용어 | 구분 | 최종 건수 | 경로 |');
    buffer.writeln('|------|------|-----------|------|');
    for (final row in retained) {
      final paths = (row['paths'] as List).join(', ');
      buffer.writeln(
        '| ${row['literal']} | ${row['disposition']} '
        '| ${row['finalCount']} | $paths |',
      );
    }
    buffer.writeln();
  }

  return buffer.toString();
}

List<int> _readRegularFile(String path) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw _ReportError('Expected a regular, non-link file: $path');
  }
  return File(path).readAsBytesSync();
}

Map<String, Object?> _decodeMap(List<int> bytes, String label) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) throw const FormatException();
    return decoded.cast<String, Object?>();
  } on FormatException {
    throw _ReportError('$label must be valid UTF-8 JSON object.');
  }
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _canonicalJson(Object? value) {
  if (value is Map) {
    final entries = value.entries
        .map((e) => MapEntry(e.key.toString(), e.value))
        .toList()
      ..sort((l, r) => l.key.compareTo(r.key));
    return '{${entries.map((e) => '${jsonEncode(e.key)}:${_canonicalJson(e.value)}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonicalJson).join(',')}]';
  return jsonEncode(value);
}
