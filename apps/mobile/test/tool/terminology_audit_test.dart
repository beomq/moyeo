import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/flutter_sdk.dart';

void main() {
  test(
    '[RED:terminology_or_harness_contract_missing] emits canonical baseline inventory from the immutable oracle',
    () async {
      final temporary = await Directory.systemTemp.createTemp('moyeo-terms-');
      addTearDown(() => temporary.delete(recursive: true));
      final source = Directory('${temporary.path}/lib')..createSync();
      File(
        '${source.path}/sample.dart',
      ).writeAsStringSync("const label = '가고 싶은 곳';\n");
      final occurrence = <String, Object?>{
        'id': 'baseline-0001',
        'path': 'sample.dart',
        'literal': '가고 싶은 곳',
        'context': 'place_candidate_label',
        'ordinal': 1,
        'count': 1,
        'category': 'contextual',
        'disposition': 'retain',
      };
      final oracleData = <String, Object?>{
        'schemaVersion': 1,
        'sourceRoot': 'lib',
        'excludedSuffixes': <String>['.freezed.dart', '.g.dart'],
        'forbiddenLiterals': <String>['금지어'],
        'occurrenceOrdering': <String, Object?>{},
        'finalPhraseLedger': <Object?>[],
        'baselineOccurrences': <Object?>[occurrence],
        'finalExpectedOccurrences': <Object?>[
          <String, Object?>{
            'path': 'sample.dart',
            'literal': '가고 싶은 곳',
            'context': 'place_candidate_label',
            'count': 1,
          },
        ],
      };
      final oracle = File('${temporary.path}/oracle.json')
        ..writeAsStringSync(jsonEncode(oracleData));
      final projection = <String, Object?>{
        'schemaVersion': 1,
        'oracleSha256': sha256.convert(oracle.readAsBytesSync()).toString(),
        'sourceRoot': 'lib',
        'excludedSuffixes': <String>['.freezed.dart', '.g.dart'],
        'forbiddenLiterals': <String>['금지어'],
        'finalPhraseLedger': <Object?>[],
        'baselineOccurrences': <Object?>[occurrence],
        'finalExpectedOccurrences': <Object?>[
          <String, Object?>{
            'path': 'sample.dart',
            'literal': '가고 싶은 곳',
            'context': 'place_candidate_label',
            'count': 1,
          },
        ],
      };
      final rules = File('${temporary.path}/rules.json')
        ..writeAsStringSync('${_canonicalJson(projection)}\n');
      final dart = flutterDartExecutable;
      final baseline = await Process.run(dart, <String>[
        'tool/terminology_audit.dart',
        '--mode',
        'baseline-inventory',
        '--source-root',
        source.path,
        '--rules',
        rules.path,
        '--oracle',
        oracle.path,
        '--stdout',
      ]);

      expect(
        baseline.exitCode,
        0,
        reason: '${baseline.stdout}\n${baseline.stderr}',
      );
      expect(baseline.stdout, endsWith('\n'));
      expect(baseline.stderr, isEmpty);
      expect(
        (jsonDecode(baseline.stdout as String)
            as Map<String, Object?>)['occurrences'],
        <Object?>[occurrence],
      );

      final finalAudit = await Process.run(dart, <String>[
        'tool/terminology_audit.dart',
        '--mode',
        'final-enforce',
        '--source-root',
        source.path,
        '--rules',
        rules.path,
        '--oracle',
        oracle.path,
        '--stdout',
      ]);
      expect(
        finalAudit.exitCode,
        0,
        reason: '${finalAudit.stdout}\n${finalAudit.stderr}',
      );
      expect(finalAudit.stderr, isEmpty);
      final expected = File('${temporary.path}/expected.json')
        ..writeAsStringSync(finalAudit.stdout as String);
      final expectAudit = await Process.run(dart, <String>[
        'tool/terminology_audit.dart',
        '--mode',
        'final-enforce',
        '--source-root',
        source.path,
        '--rules',
        rules.path,
        '--oracle',
        oracle.path,
        '--expect',
        expected.path,
      ]);
      expect(
        expectAudit.exitCode,
        0,
        reason: '${expectAudit.stdout}\n${expectAudit.stderr}',
      );
      expect(expectAudit.stdout, isEmpty);
      expect(expectAudit.stderr, isEmpty);

      File(
        '${source.path}/sample.dart',
      ).writeAsStringSync("const label = '금지어';\n");
      final forbiddenFinal = await Process.run(dart, <String>[
        'tool/terminology_audit.dart',
        '--mode',
        'final-enforce',
        '--source-root',
        source.path,
        '--rules',
        rules.path,
        '--oracle',
        oracle.path,
        '--stdout',
      ]);
      expect(forbiddenFinal.exitCode, 65);
      expect(forbiddenFinal.stdout, isEmpty);
      expect(
        forbiddenFinal.stderr,
        contains('Forbidden literal remains: sample.dart 금지어'),
      );

      File('${source.path}/sample.dart').writeAsStringSync(
        "const label = '가고 싶은 곳'; const extra = '가고 싶은 곳';\n",
      );
      final staleBaseline = await Process.run(dart, <String>[
        'tool/terminology_audit.dart',
        '--mode',
        'baseline-inventory',
        '--source-root',
        source.path,
        '--rules',
        rules.path,
        '--oracle',
        oracle.path,
        '--stdout',
      ]);
      expect(staleBaseline.exitCode, 65);
      expect(staleBaseline.stdout, isEmpty);
    },
  );
}

String _canonicalJson(Object? value) {
  if (value is Map) {
    final entries =
        value.entries
            .map((entry) => MapEntry(entry.key.toString(), entry.value))
            .toList()
          ..sort((left, right) => left.key.compareTo(right.key));
    return '{${entries.map((entry) => '${jsonEncode(entry.key)}:${_canonicalJson(entry.value)}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonicalJson).join(',')}]';
  return jsonEncode(value);
}
