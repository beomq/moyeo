import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _statusPath = 'docs/release/apple-sign-in.status.json';
const _checklistPath = 'docs/release/apple-sign-in.md';
const _statusVerifier = 'tool/verify_apple_sign_in_release_status.dart';
const _sourceAssertion = 'tool/assert_apple_entitlement.dart';

const _gateIds = <String>[
  'apple_app_id_capability',
  'distribution_provisioning_profile',
  'supabase_apple_provider',
  'signed_release_ipa',
  'first_authorization_hide_my_email',
  'returning_authorization_profile_preservation',
  'cancel_flow',
  'single_router_redirect',
  'google_kakao_regression',
  'app_store_agreements',
];

void main() {
  test('release status starts with the exact ten owner gates pending', () {
    final status = _status();
    final gates = _gates(status);
    final checklist = File(_checklistPath).readAsStringSync();

    expect(status['schemaVersion'], 1);
    expect(status['status'], 'CODE_COMPLETE_USER_GATES_PENDING');
    expect(gates.map((gate) => gate['id']), _gateIds);
    for (final gate in gates) {
      expect(gate['authority'], contains('owner'));
      expect(gate['status'], 'pending');
      expect(gate['evidence'], isNull);
      expect(gate['verifiedAt'], isNull);
      expect(_occurrences(checklist, '`${gate['id']}`'), 1);
      expect(_occurrences(checklist, '${gate['description']}'), 1);
    }
  });

  test(
    'source assertion and pending release status verifier accept checked-in contracts',
    () async {
      final temporary = await _temporary('moyeo-apple-status-valid-');
      addTearDown(() => temporary.delete(recursive: true));

      final source = await Process.run('fvm', <String>[
        'dart',
        _sourceAssertion,
        '--entitlements',
        'ios/Runner/Runner.entitlements',
        '--release-entitlements',
        'ios/Runner/RunnerRelease.entitlements',
        '--project',
        'ios/Runner.xcodeproj/project.pbxproj',
        '--pub-lock',
        'pubspec.lock',
      ]);
      expect(source.exitCode, 0, reason: _output(source));
      expect(
        _output(source),
        contains('"apple_sign_in_entitlement":["Default"]'),
      );
      expect(
        _output(source),
        contains(
          Platform.isMacOS
              ? '"linked_product":"sign_in_with_apple"'
              : '"linked_product":"not_checked"',
        ),
      );

      final status = await _runStatus(temporary);
      expect(status.exitCode, 0, reason: _output(status));
      expect(_output(status), contains('CODE_COMPLETE_USER_GATES_PENDING'));
    },
  );

  test('Apple release check rejects a transitive Apple dependency', () async {
    final temporary = await _temporary('apple-indirect-');
    addTearDown(() => temporary.delete(recursive: true));
    final lock = File('${temporary.path}/pubspec.lock')..writeAsStringSync(
      File('pubspec.lock').readAsStringSync().replaceFirst(
        '  sign_in_with_apple:\n    dependency: "direct main"',
        '  sign_in_with_apple:\n    dependency: transitive',
      ),
    );
    final source = await Process.run('fvm', <String>[
      'dart',
      _sourceAssertion,
      '--pub-lock',
      lock.path,
    ]);
    expect(source.exitCode, 1, reason: _output(source));
    expect(source.stderr, contains('apple_package_lock'));
  });

  test('Apple release check names the Swift product it found linked', () async {
    final temporary = await _temporary('apple-linked-');
    addTearDown(() => temporary.delete(recursive: true));
    final manifest = File('${temporary.path}/Package.swift')
      ..writeAsStringSync('''
        .package(name: "sign_in_with_apple", path: "../.packages/sign_in_with_apple"),
        .product(name: "sign-in-with-apple", package: "sign_in_with_apple"),
      ''');
    final source = await Process.run('fvm', <String>[
      'dart',
      _sourceAssertion,
      '--manifest',
      manifest.path,
    ]);
    expect(source.exitCode, 0, reason: _output(source));
    expect(source.stdout, contains('"linked_product":"sign_in_with_apple"'));
  });

  test('Apple release check rejects an unlinked Swift product', () async {
    final temporary = await _temporary('apple-unlinked-');
    addTearDown(() => temporary.delete(recursive: true));
    final manifest = File('${temporary.path}/Package.swift')
      ..writeAsStringSync('''
        .package(name: "sign_in_with_apple", path: "../.packages/sign_in_with_apple"),
        .product(name: "share-plus", package: "share_plus"),
      ''');
    final source = await Process.run('fvm', <String>[
      'dart',
      _sourceAssertion,
      '--manifest',
      manifest.path,
    ]);
    expect(source.exitCode, 1, reason: _output(source));
    expect(source.stderr, contains('apple_swift_dependency'));
  });

  test(
    'release status verifier rejects stale summary, reordered gates, and escaped evidence',
    () async {
      final temporary = await _temporary('moyeo-apple-status-invalid-');
      addTearDown(() => temporary.delete(recursive: true));
      final statusFile = File('${temporary.path}/status.json');
      final checklistFile = File('${temporary.path}/checklist.md')
        ..writeAsStringSync(File(_checklistPath).readAsStringSync());

      final staleSummary = _status();
      staleSummary['status'] = 'EXTERNAL_GATES_VERIFIED';
      statusFile.writeAsStringSync(jsonEncode(staleSummary));
      final summaryResult = await _runStatus(
        temporary,
        statusPath: statusFile.path,
        checklistPath: checklistFile.path,
      );
      expect(summaryResult.exitCode, isNot(0), reason: _output(summaryResult));
      expect(_output(summaryResult), contains('top_level_status'));

      final reordered = _status();
      final gates = _gates(reordered);
      reordered['gates'] = <Map<String, dynamic>>[
        gates[1],
        gates[0],
        ...gates.skip(2),
      ];
      statusFile.writeAsStringSync(jsonEncode(reordered));
      final reorderResult = await _runStatus(
        temporary,
        statusPath: statusFile.path,
        checklistPath: checklistFile.path,
      );
      expect(reorderResult.exitCode, isNot(0), reason: _output(reorderResult));
      expect(_output(reorderResult), contains('gate_identity_or_order'));

      final escaped = _status();
      final escapedGates = _gates(escaped);
      escapedGates.first
        ..['status'] = 'verified'
        ..['evidence'] = '../outside.json'
        ..['verifiedAt'] = '2026-07-22T00:00:00Z';
      escaped['gates'] = escapedGates;
      statusFile.writeAsStringSync(jsonEncode(escaped));
      final escapedResult = await _runStatus(
        temporary,
        statusPath: statusFile.path,
        checklistPath: checklistFile.path,
      );
      expect(escapedResult.exitCode, isNot(0), reason: _output(escapedResult));
      expect(_output(escapedResult), contains('evidence_path'));
    },
  );

  test(
    'external owner ledger verifies only with no-follow evidence and valid UTC timestamps',
    () async {
      final temporary = await _temporary('moyeo-apple-owner-contract-');
      addTearDown(() => temporary.delete(recursive: true));
      final ownerGates = Directory('${temporary.path}/owner-gates')
        ..createSync();
      final status = _status();
      final gates = _gates(status);
      for (final gate in gates) {
        final evidence = 'owner-gates/${gate['id']}.json';
        File(
          '${temporary.path}/$evidence',
        ).writeAsStringSync('{"verified":true}\n');
        gate
          ..['status'] = 'verified'
          ..['evidence'] = evidence
          ..['verifiedAt'] = '2026-07-22T00:00:00Z';
      }
      status
        ..['status'] = 'EXTERNAL_GATES_VERIFIED'
        ..['gates'] = gates;
      final statusFile = File('${ownerGates.path}/apple-sign-in.status.json')
        ..writeAsStringSync(jsonEncode(status));

      final accepted = await _runStatus(temporary, statusPath: statusFile.path);
      expect(accepted.exitCode, 0, reason: _output(accepted));
      expect(_output(accepted), contains('EXTERNAL_GATES_VERIFIED'));
      expect(_output(accepted), contains('owner_contract'));

      final firstEvidence = File(
        '${temporary.path}/${gates.first['evidence']}',
      );
      firstEvidence.deleteSync();
      Link(
        firstEvidence.path,
      ).createSync('${temporary.path}/${gates[1]['evidence']}');
      final linked = await _runStatus(temporary, statusPath: statusFile.path);
      expect(linked.exitCode, isNot(0), reason: _output(linked));
      expect(_output(linked), contains('evidence_path'));
    },
  );

  test(
    'release tooling rejects secret-shaped checklist text without echoing it',
    () async {
      final temporary = await _temporary('moyeo-apple-status-secret-');
      addTearDown(() => temporary.delete(recursive: true));
      const sensitiveFixture = 'fixture-sensitive-value';
      final checklist = File('${temporary.path}/checklist.md')
        ..writeAsStringSync(
          '${File(_checklistPath).readAsStringSync()}\n'
          'token=$sensitiveFixture\n',
        );

      final result = await _runStatus(temporary, checklistPath: checklist.path);

      expect(result.exitCode, isNot(0), reason: _output(result));
      expect(_output(result), contains('secret_shape'));
      expect(_output(result), isNot(contains(sensitiveFixture)));
    },
  );
}

Map<String, dynamic> _status() {
  final decoded = jsonDecode(File(_statusPath).readAsStringSync()) as Map;
  return Map<String, dynamic>.from(decoded);
}

List<Map<String, dynamic>> _gates(Map<String, dynamic> status) {
  final values = status['gates'] as List;
  return values
      .map((value) => Map<String, dynamic>.from(value as Map))
      .toList(growable: false);
}

Future<Directory> _temporary(String prefix) {
  return Directory.systemTemp.createTemp(prefix);
}

Future<ProcessResult> _runStatus(
  Directory attemptRoot, {
  String statusPath = _statusPath,
  String checklistPath = _checklistPath,
}) {
  return Process.run('fvm', <String>[
    'dart',
    _statusVerifier,
    '--status',
    statusPath,
    '--checklist',
    checklistPath,
    '--attempt-root',
    attemptRoot.path,
  ]);
}

int _occurrences(String value, String needle) {
  return RegExp(RegExp.escape(needle)).allMatches(value).length;
}

String _output(ProcessResult result) {
  return 'stdout: ${result.stdout}\nstderr: ${result.stderr}';
}
