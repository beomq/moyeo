import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('task receipt schema requires runner rules identity fields', () {
    final schema =
        jsonDecode(File('tool/task_receipt_schema.json').readAsStringSync())
            as Map<String, Object?>;
    final required = (schema['required'] as List).cast<String>();
    final properties = schema['properties'] as Map<String, Object?>;

    expect(required, containsAll(<String>['rulesPath', 'rulesSha256']));
    expect(properties['rulesPath'], <String, Object?>{'type': 'string'});
    expect(properties['rulesSha256'], <String, Object?>{
      'type': 'string',
      'pattern': r'^[0-9a-f]{64}$',
    });
  });

  test(
    'task receipt verifier supports baseline-only and binds current rules',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-receipt-verifier-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final plan = File('${temporary.path}/plan.md')
        ..writeAsStringSync('- [ ] 1. Baseline\n');
      _writeTaskOneVerifierFixture(temporary, plan);
      final dart = File('.fvm/flutter_sdk/bin/dart').absolute.path;

      final baselineOnly = await Process.run(dart, <String>[
        'tool/verify_task_receipts.dart',
        '--plan',
        plan.path,
        '--dir',
        '${temporary.path}/receipts',
        '--required-baseline',
        '1',
      ]);
      expect(
        baselineOnly.exitCode,
        0,
        reason: '${baselineOnly.stdout}\n${baselineOnly.stderr}',
      );

      _mutateReceipt(temporary, <String, Object?>{'rulesSha256': '0' * 64});
      final forgedHash = await Process.run(dart, <String>[
        'tool/verify_task_receipts.dart',
        '--plan',
        plan.path,
        '--dir',
        '${temporary.path}/receipts',
        '--required-baseline',
        '1',
      ]);
      expect(forgedHash.exitCode, 65);

      _writeTaskOneVerifierFixture(temporary, plan);
      final copiedRules = File('${temporary.path}/copied-rules.json')
        ..writeAsBytesSync(
          File('tool/task_receipt_rules.json').readAsBytesSync(),
        );
      _mutateReceipt(temporary, <String, Object?>{
        'rulesPath': copiedRules.resolveSymbolicLinksSync(),
      });
      final forgedPath = await Process.run(dart, <String>[
        'tool/verify_task_receipts.dart',
        '--plan',
        plan.path,
        '--dir',
        '${temporary.path}/receipts',
        '--required-baseline',
        '1',
      ]);
      expect(forgedPath.exitCode, 65);
    },
  );

  test(
    'task evidence runner binds a canonical plan hash in a baseline receipt',
    () async {
      final temporary = await Directory.systemTemp.createTemp('moyeo-receipt-');
      addTearDown(() => temporary.delete(recursive: true));
      final plan = File('${temporary.path}/plan.md')
        ..writeAsStringSync('- [ ] 1. Baseline\n');
      final child = File('${temporary.path}/child.dart')
        ..writeAsStringSync('void main() {}\n');
      final dart = File('.fvm/flutter_sdk/bin/dart').absolute.path;
      final rules = File('${temporary.path}/rules.json')..writeAsStringSync(
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'rules': <Object?>[
            <String, Object?>{
              'id': 'task1_baseline',
              'task': 1,
              'phase': 'baseline',
              'expectExit': 'zero',
              'argv': <String>[
                File('.fvm/flutter_sdk/bin/dart').absolute.path,
                child.path,
              ],
              'artifacts': <Object?>[],
            },
            <String, Object?>{
              'id': 'task2_green',
              'task': 2,
              'phase': 'green',
              'expectExit': 'zero',
              'argv': <String>[dart, child.path],
              'artifacts': <Object?>[],
            },
          ],
        }),
      );
      final result = await Process.run(dart, <String>[
        'tool/task_evidence_runner.dart',
        '--plan',
        plan.path,
        '--rules',
        rules.path,
        '--attempt-root',
        temporary.path,
        '--task',
        '1',
        '--phase',
        'baseline',
        '--rule',
        'task1_baseline',
        '--expect-exit',
        'zero',
        '--',
        dart,
        child.path,
      ]);

      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      final receipt = File('${temporary.path}/receipts/task-1-baseline.json');
      expect(receipt.existsSync(), isTrue);
      final decoded =
          jsonDecode(receipt.readAsStringSync()) as Map<String, Object?>;
      expect(decoded['planPath'], plan.resolveSymbolicLinksSync());
      expect(decoded['exitCode'], 0);
      expect(decoded['trustedInputs'], isA<List<Object?>>());
      final stdoutArtifact = decoded['stdoutArtifact'] as Map<String, Object?>;
      expect(
        File('${temporary.path}/${stdoutArtifact['path']}').existsSync(),
        isTrue,
      );
      final refreshed = await Process.run(dart, <String>[
        'tool/task_evidence_runner.dart',
        '--plan',
        plan.path,
        '--rules',
        rules.path,
        '--attempt-root',
        temporary.path,
        '--task',
        '1',
        '--phase',
        'baseline',
        '--rule',
        'task1_baseline',
        '--expect-exit',
        'zero',
        '--',
        dart,
        child.path,
      ]);
      expect(
        refreshed.exitCode,
        0,
        reason: '${refreshed.stdout}\n${refreshed.stderr}',
      );

      final forgedRules = File('${temporary.path}/forged-rules.json')
        ..writeAsStringSync(rules.readAsStringSync());
      final forgedRefresh = await _runTask(
        dart,
        plan,
        forgedRules,
        temporary,
        child,
        task: 1,
        phase: 'baseline',
        rule: 'task1_baseline',
      );
      expect(forgedRefresh.exitCode, 65);

      final forged = await _runTask(
        dart,
        plan,
        forgedRules,
        temporary,
        child,
        task: 2,
        phase: 'green',
        rule: 'task2_green',
      );
      expect(forged.exitCode, 65);

      plan.writeAsStringSync('- [x] 1. Baseline\n');
      final checkboxOnly = await _runTask(
        dart,
        plan,
        rules,
        temporary,
        child,
        task: 2,
        phase: 'green',
        rule: 'task2_green',
      );
      expect(
        checkboxOnly.exitCode,
        0,
        reason: '${checkboxOnly.stdout}\n${checkboxOnly.stderr}',
      );
      final repeated = await _runTask(
        dart,
        plan,
        rules,
        temporary,
        child,
        task: 2,
        phase: 'green',
        rule: 'task2_green',
      );
      expect(repeated.exitCode, 65);

      plan.writeAsStringSync('- [x] 1. Baseline\n  - [x] 2. Nested\n');
      final nestedDrift = await _runTask(
        dart,
        plan,
        rules,
        temporary,
        child,
        task: 2,
        phase: 'green',
        rule: 'task2_green',
      );
      expect(nestedDrift.exitCode, 65);

      for (final drift in <String>[
        '- [x] 1. Renamed baseline\n',
        '- [x]  1. Baseline\n',
        '- [x] 1. Baseline\n\n',
      ]) {
        plan.writeAsStringSync(drift);
        final result = await _runTask(
          dart,
          plan,
          rules,
          temporary,
          child,
          task: 2,
          phase: 'green',
          rule: 'task2_green',
        );
        expect(result.exitCode, 65, reason: 'drift=$drift');
      }
    },
  );

  test(
    'task evidence runner stores and forwards red output in redacted form',
    () async {
      final temporary = await Directory.systemTemp.createTemp('moyeo-redact-');
      addTearDown(() => temporary.delete(recursive: true));
      final plan = File('${temporary.path}/plan.md')
        ..writeAsStringSync('- [ ] 1. Baseline\n');
      final success = File('${temporary.path}/success.dart')
        ..writeAsStringSync('void main() {}\n');
      final failure = File('${temporary.path}/failure.dart')..writeAsStringSync(
        "import 'dart:io'; void main() { stderr.write('API_KEY=do-not-leak https://example.test/callback?access_token=query-secret&safe=1 [RED:fixture_marker]'); exit(64); }",
      );
      final dart = File('.fvm/flutter_sdk/bin/dart').absolute.path;
      final rules = File('${temporary.path}/rules.json')..writeAsStringSync(
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'rules': <Object?>[
            <String, Object?>{
              'id': 'task1_baseline',
              'task': 1,
              'phase': 'baseline',
              'expectExit': 'zero',
              'argv': <String>[dart, success.path],
              'artifacts': <Object?>[],
            },
            <String, Object?>{
              'id': 'task2_red',
              'task': 2,
              'phase': 'red',
              'expectExit': 'nonzero',
              'redMarker': '[RED:fixture_marker]',
              'argv': <String>[dart, failure.path],
              'artifacts': <Object?>[],
            },
          ],
        }),
      );
      final baseline = await Process.run(dart, <String>[
        'tool/task_evidence_runner.dart',
        '--plan',
        plan.path,
        '--rules',
        rules.path,
        '--attempt-root',
        temporary.path,
        '--task',
        '1',
        '--phase',
        'baseline',
        '--rule',
        'task1_baseline',
        '--expect-exit',
        'zero',
        '--',
        dart,
        success.path,
      ]);
      expect(
        baseline.exitCode,
        0,
        reason: '${baseline.stdout}\n${baseline.stderr}',
      );
      final red = await _runTask(
        dart,
        plan,
        rules,
        temporary,
        failure,
        task: 2,
        phase: 'red',
        rule: 'task2_red',
        expectExit: 'nonzero',
      );
      expect(red.exitCode, 0, reason: '${red.stdout}\n${red.stderr}');
      expect(red.stdout, isNot(contains('do-not-leak')));
      expect(red.stderr, isNot(contains('do-not-leak')));
      expect(red.stdout, isNot(contains('query-secret')));
      expect(red.stderr, isNot(contains('query-secret')));
      final receipt =
          jsonDecode(
                File(
                  '${temporary.path}/receipts/task-2-red.json',
                ).readAsStringSync(),
              )
              as Map<String, Object?>;
      final descriptor = receipt['stderrArtifact'] as Map<String, Object?>;
      final stored =
          File('${temporary.path}/${descriptor['path']}').readAsStringSync();
      expect(stored, isNot(contains('do-not-leak')));
      expect(stored, isNot(contains('query-secret')));
      expect(stored, contains('[REDACTED]'));
      expect(stored, contains('[RED:fixture_marker]'));
    },
  );

  test(
    'task evidence runner rejects command-substitution tokens before spawning',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-receipt-substitution-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final plan = File('${temporary.path}/plan.md')
        ..writeAsStringSync('- [ ] 1. Baseline\n');
      final child = File('${temporary.path}/child.dart')
        ..writeAsStringSync('void main() {}\n');
      final dart = File('.fvm/flutter_sdk/bin/dart').absolute.path;
      final rules = File('${temporary.path}/rules.json')..writeAsStringSync(
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'rules': <Object?>[
            <String, Object?>{
              'id': 'task1_baseline',
              'task': 1,
              'phase': 'baseline',
              'expectExit': 'zero',
              'argv': <String>[dart, child.path, r'`uname`'],
              'artifacts': <Object?>[],
            },
          ],
        }),
      );

      final result = await Process.run(dart, <String>[
        'tool/task_evidence_runner.dart',
        '--plan',
        plan.path,
        '--rules',
        rules.path,
        '--attempt-root',
        temporary.path,
        '--task',
        '1',
        '--phase',
        'baseline',
        '--rule',
        'task1_baseline',
        '--expect-exit',
        'zero',
        '--',
        dart,
        child.path,
        r'`uname`',
      ]);

      expect(result.exitCode, 65);
      expect(
        File('${temporary.path}/receipts/task-1-baseline.json').existsSync(),
        isFalse,
      );
    },
  );

  test(
    'task evidence runner rejects alternate task phase rule identities',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-receipt-rule-identity-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final plan = File('${temporary.path}/plan.md')
        ..writeAsStringSync('- [ ] 1. Baseline\n');
      final child = File('${temporary.path}/child.dart')
        ..writeAsStringSync('void main() {}\n');
      final dart = File('.fvm/flutter_sdk/bin/dart').absolute.path;
      final argv = <String>[dart, child.path];
      final rules = File('${temporary.path}/rules.json')..writeAsStringSync(
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'rules': <Object?>[
            <String, Object?>{
              'id': 'task1_baseline',
              'task': 1,
              'phase': 'baseline',
              'expectExit': 'zero',
              'argv': argv,
              'artifacts': <Object?>[],
            },
            <String, Object?>{
              'id': 'task1_forged_baseline',
              'task': 1,
              'phase': 'baseline',
              'expectExit': 'zero',
              'argv': argv,
              'artifacts': <Object?>[],
            },
          ],
        }),
      );

      final result = await _runTask(
        dart,
        plan,
        rules,
        temporary,
        child,
        task: 1,
        phase: 'baseline',
        rule: 'task1_forged_baseline',
      );

      expect(result.exitCode, 65);
      expect(
        File('${temporary.path}/receipts/task-1-baseline.json').existsSync(),
        isFalse,
      );
    },
  );
}

Future<ProcessResult> _runTask(
  String dart,
  File plan,
  File rules,
  Directory temporary,
  File child, {
  required int task,
  required String phase,
  required String rule,
  String expectExit = 'zero',
}) {
  return Process.run(dart, <String>[
    'tool/task_evidence_runner.dart',
    '--plan',
    plan.path,
    '--rules',
    rules.path,
    '--attempt-root',
    temporary.path,
    '--task',
    '$task',
    '--phase',
    phase,
    '--rule',
    rule,
    '--expect-exit',
    expectExit,
    '--',
    dart,
    child.path,
  ]);
}

void _writeTaskOneVerifierFixture(Directory temporary, File plan) {
  final receipts = Directory('${temporary.path}/receipts')..createSync();
  final output = Directory('${receipts.path}/output')..createSync();
  final baseline = Directory('${temporary.path}/baseline')..createSync();
  final stdoutFile = File('${output.path}/task-1-baseline.stdout')
    ..writeAsStringSync('');
  final stderrFile = File('${output.path}/task-1-baseline.stderr')
    ..writeAsStringSync('');
  final manifest = File('${baseline.path}/manifest.json')
    ..writeAsStringSync('{}\n');
  final rulesFile = File('tool/task_receipt_rules.json');
  final rulesDocument =
      jsonDecode(rulesFile.readAsStringSync()) as Map<String, Object?>;
  final rule = (rulesDocument['rules'] as List)
      .cast<Map>()
      .map((entry) => entry.cast<String, Object?>())
      .singleWhere(
        (entry) => entry['task'] == 1 && entry['phase'] == 'baseline',
      );
  final logicalArgv = (rule['argv'] as List).cast<String>();
  final mobileRoot = Directory.current.resolveSymbolicLinksSync();
  final gitRoot =
      Directory(mobileRoot).parent.parent.resolveSymbolicLinksSync();
  final started = DateTime.now().toUtc().subtract(const Duration(seconds: 2));
  final finished = started.add(const Duration(seconds: 1));
  final receipt = <String, Object?>{
    'schemaVersion': 1,
    'task': 1,
    'phase': 'baseline',
    'rule': rule['id'],
    'planPath': plan.resolveSymbolicLinksSync(),
    'planSha256': _canonicalPlanSha256(plan),
    'rulesPath': rulesFile.resolveSymbolicLinksSync(),
    'rulesSha256': _sha256File(rulesFile),
    'cwdToken': '@mobileRoot',
    'logicalArgv': logicalArgv,
    'resolvedArgv': logicalArgv
        .map(
          (token) => _resolveReceiptToken(
            token,
            gitRoot: gitRoot,
            mobileRoot: mobileRoot,
            attemptRoot: temporary.resolveSymbolicLinksSync(),
          ),
        )
        .toList(growable: false),
    'startedAtUtc': started.toIso8601String(),
    'finishedAtUtc': finished.toIso8601String(),
    'exitCode': 0,
    'stdoutSha256': _sha256File(stdoutFile),
    'stderrSha256': _sha256File(stderrFile),
    'stdoutArtifact': _descriptorFor(stdoutFile, temporary),
    'stderrArtifact': _descriptorFor(stderrFile, temporary),
    'artifacts': <Object?>[_descriptorFor(manifest, temporary)],
    'trustedInputs': _trustedInputPaths
        .map((path) => _descriptorFor(File(path), Directory(mobileRoot)))
        .toList(growable: false),
  };
  File(
    '${receipts.path}/task-1-baseline.json',
  ).writeAsStringSync('${jsonEncode(receipt)}\n');
}

void _mutateReceipt(Directory temporary, Map<String, Object?> replacement) {
  final receipt = File('${temporary.path}/receipts/task-1-baseline.json');
  final decoded =
      jsonDecode(receipt.readAsStringSync()) as Map<String, Object?>;
  decoded.addAll(replacement);
  receipt.writeAsStringSync('${jsonEncode(decoded)}\n');
}

Map<String, Object?> _descriptorFor(File file, Directory root) {
  final rootPath = root.resolveSymbolicLinksSync();
  final filePath = file.resolveSymbolicLinksSync();
  final relative = filePath
      .substring('$rootPath${Platform.pathSeparator}'.length)
      .replaceAll(Platform.pathSeparator, '/');
  return <String, Object?>{
    'path': relative,
    'size': file.lengthSync(),
    'sha256': _sha256File(file),
  };
}

String _sha256File(File file) =>
    sha256.convert(file.readAsBytesSync()).toString();

String _canonicalPlanSha256(File plan) {
  final normalized = plan.readAsStringSync().replaceAllMapped(
    RegExp(r'^- \[x\] ((?:[1-8]|F[1-4])\.)', multiLine: true),
    (match) => '- [ ] ${match.group(1)}',
  );
  return sha256.convert(utf8.encode(normalized)).toString();
}

String _resolveReceiptToken(
  String token, {
  required String gitRoot,
  required String mobileRoot,
  required String attemptRoot,
}) {
  const roots = <String, String>{
    '@gitRoot': 'git',
    '@mobileRoot': 'mobile',
    '@attemptRoot': 'attempt',
  };
  for (final entry in roots.entries) {
    if (token == entry.key || token.startsWith('${entry.key}/')) {
      final root = switch (entry.value) {
        'git' => gitRoot,
        'mobile' => mobileRoot,
        _ => attemptRoot,
      };
      return '$root${token.substring(entry.key.length)}';
    }
  }
  return token;
}

const _trustedInputPaths = <String>[
  'pubspec.yaml',
  'pubspec.lock',
  'tool/artifact_writer.dart',
  'tool/worktree_baseline.dart',
  'tool/worktree_baseline.schema.json',
  'tool/worktree_edit_allowlist.json',
  'tool/task_evidence_runner.dart',
  'tool/task_receipt_schema.json',
  'tool/task_receipt_rules.json',
  'tool/verify_task_receipts.dart',
  'tool/qa_surface_oracle.json',
  'tool/terminology_policy_oracle.json',
  'tool/terminology_audit.dart',
  'tool/verify_dependency_pins.dart',
];
