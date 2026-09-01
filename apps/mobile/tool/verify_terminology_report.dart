import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Verifies that a terminology report (JSON + Markdown) is consistent with
/// the baseline audit, final audit, rules, and oracle.
///
/// Usage:
///   `dart run tool/verify_terminology_report.dart`
///     `--baseline-audit <path> --final-audit <path>`
///     `--rules <path> --oracle <path>`
///     `--report <markdown-path> --json <json-path>`
Future<void> main(List<String> arguments) async {
  try {
    final request = _Request.parse(arguments);
    request.verify();
    stdout.writeln('Terminology report verification passed.');
  } on _VerifyError catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

class _VerifyError {
  const _VerifyError(this.message);
  final String message;
}

class _Request {
  const _Request({
    required this.baselineAudit,
    required this.finalAudit,
    required this.rules,
    required this.oracle,
    required this.report,
    required this.json,
  });

  final String baselineAudit;
  final String finalAudit;
  final String rules;
  final String oracle;
  final String report;
  final String json;

  static _Request parse(List<String> arguments) {
    String? baselineAudit;
    String? finalAudit;
    String? rules;
    String? oracle;
    String? report;
    String? json;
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
        case '--report':
          report = _value(arguments, ++index, option);
        case '--json':
          json = _value(arguments, ++index, option);
        default:
          throw _VerifyError('Unknown argument: $option');
      }
    }
    if (baselineAudit == null ||
        finalAudit == null ||
        rules == null ||
        oracle == null ||
        report == null ||
        json == null) {
      throw const _VerifyError(
        'Expected --baseline-audit, --final-audit, --rules, --oracle, '
        '--report, and --json.',
      );
    }
    return _Request(
      baselineAudit: baselineAudit,
      finalAudit: finalAudit,
      rules: rules,
      oracle: oracle,
      report: report,
      json: json,
    );
  }

  static String _value(List<String> arguments, int index, String option) {
    if (index >= arguments.length || arguments[index].isEmpty) {
      throw _VerifyError('Missing value for $option.');
    }
    return arguments[index];
  }

  void verify() {
    final oracleBytes = _readRegularFile(oracle);
    final oracleSha = sha256.convert(oracleBytes).toString();

    // Verify JSON report.
    final jsonBytes = _readRegularFile(json);
    final jsonReport = _decodeMap(jsonBytes, 'report JSON');
    if (jsonReport['schemaVersion'] != 1) {
      throw const _VerifyError('Report JSON schemaVersion must be 1.');
    }
    if (jsonReport['oracleSha256'] != oracleSha) {
      throw const _VerifyError(
        'Report JSON oracle SHA does not match the oracle file.',
      );
    }

    // Verify baseline audit binding.
    final baselineBytes = _readRegularFile(baselineAudit);
    final baseline = _decodeMap(baselineBytes, 'baseline-audit');
    if (baseline['oracleSha256'] != oracleSha) {
      throw const _VerifyError(
        'Baseline audit oracle SHA does not match the oracle file.',
      );
    }

    // Verify final audit binding.
    final finalBytes = _readRegularFile(finalAudit);
    final final_ = _decodeMap(finalBytes, 'final-audit');
    if (final_['oracleSha256'] != oracleSha) {
      throw const _VerifyError(
        'Final audit oracle SHA does not match the oracle file.',
      );
    }

    // Verify rules binding.
    final rulesBytes = _readRegularFile(rules);
    final rulesValue = _decodeMap(rulesBytes, 'rules');
    if (rulesValue['oracleSha256'] != oracleSha) {
      throw const _VerifyError(
        'Rules oracle SHA does not match the oracle file.',
      );
    }

    // Verify forbidden clean.
    if (jsonReport['forbiddenClean'] != true) {
      throw const _VerifyError('Report indicates forbidden violations.');
    }

    // Verify Markdown report exists and is non-empty.
    final reportBytes = _readRegularFile(report);
    final reportText = utf8.decode(reportBytes);
    if (reportText.trim().isEmpty) {
      throw const _VerifyError('Markdown report is empty.');
    }
    if (!reportText.contains('용어 마이그레이션 보고서')) {
      throw const _VerifyError(
        'Markdown report missing expected header.',
      );
    }

    // Verify summary counts reconcile.
    final summary = jsonReport['summary'] as Map<String, Object?>;
    final changed = (jsonReport['changed'] as List).length;
    final retained = (jsonReport['retained'] as List).length;
    if (summary['changedCount'] != changed) {
      throw const _VerifyError(
        'Summary changedCount does not match changed array length.',
      );
    }
    if (summary['retainedCount'] != retained) {
      throw const _VerifyError(
        'Summary retainedCount does not match retained array length.',
      );
    }
  }
}

List<int> _readRegularFile(String path) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw _VerifyError('Expected a regular, non-link file: $path');
  }
  return File(path).readAsBytesSync();
}

Map<String, Object?> _decodeMap(List<int> bytes, String label) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) throw const FormatException();
    return decoded.cast<String, Object?>();
  } on FormatException {
    throw _VerifyError('$label must be valid UTF-8 JSON object.');
  }
}
