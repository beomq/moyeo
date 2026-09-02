import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _scriptPath = 'scripts/ci/validate_release_inputs.dart';
const _schemaPath = 'config/release-inputs.schema.json';

void main() {
  test(
    'accepts a safe synthetic release-input fixture and emits redacted JSON',
    () {
      final result = _runValidator('test/fixtures/release_inputs_valid.json');

      expect(result.exitCode, 0, reason: _output(result));
      final output = _decodeOutput(result);
      expect(output['ok'], true);
      expect(output['scheme'], 'com.beomseok.moyeo');
      expect(output['androidApplicationId'], 'com.beomseok.moyeo');
      expect(output['iosBundleId'], 'com.beomseok.moyeo');
      expect(output['iosTeamId'], 'Q4E6NKD9VN');
      expect(output.containsKey('input'), isFalse);
    },
  );

  test('rejects secret-shaped fields and never echoes their values', () {
    const secretValue = 'synthetic-service-role-value-do-not-echo';
    final result = _runValidator(
      'test/fixtures/release_inputs_invalid_secret.json',
    );

    expect(result.exitCode, isNot(0), reason: _output(result));
    expect(_output(result), contains('secret_field'));
    expect(_output(result), isNot(contains(secretValue)));

    const secretValueFixture = 'synthetic-service-role-value-do-not-echo';
    final valueResult = _runValidator(
      'test/fixtures/release_inputs_invalid_secret_value.json',
    );
    expect(valueResult.exitCode, isNot(0), reason: _output(valueResult));
    expect(_output(valueResult), contains('secret_field'));
    expect(_output(valueResult), isNot(contains(secretValueFixture)));
  });

  test('rejects malformed identities and non-HTTPS external URLs', () {
    const fixtures = <String, String>{
      'test/fixtures/release_inputs_invalid_identity.json': 'scheme',
      'test/fixtures/release_inputs_invalid_application.json': 'application_id',
      'test/fixtures/release_inputs_invalid_bundle.json': 'bundle_id',
      'test/fixtures/release_inputs_invalid_team.json': 'team_id',
      'test/fixtures/release_inputs_invalid_http.json': 'https_required',
      'test/fixtures/release_inputs_missing_native.json': 'missing_native',
      'test/fixtures/release_inputs_malformed.json': 'malformed_input',
      'test/fixtures/release_inputs_invalid_android_password.json':
          'secret_field',
    };
    for (final entry in fixtures.entries) {
      final fixture = entry.key;
      final result = _runValidator(fixture);
      expect(result.exitCode, isNot(0), reason: '$fixture\n${_output(result)}');
      expect(_output(result), contains(entry.value));
    }
  });

  test('rejects explicit null for every optional external field', () {
    const fixtures = <String, String>{
      'test/fixtures/release_inputs_invalid_null_privacy_url.json':
          'privacyPolicyUrl',
      'test/fixtures/release_inputs_invalid_null_support_url.json':
          'supportUrl',
      'test/fixtures/release_inputs_invalid_null_deletion_url.json':
          'accountDeletionUrl',
      'test/fixtures/release_inputs_invalid_null_apple_store_id.json':
          'appleAppStoreId',
      'test/fixtures/release_inputs_invalid_null_play_package.json':
          'googlePlayPackageName',
    };
    for (final entry in fixtures.entries) {
      final result = _runValidator(entry.key);
      expect(
        result.exitCode,
        isNot(0),
        reason: '${entry.value}\n${_output(result)}',
      );
      expect(_output(result), contains('external_field_type'));
    }
  });

  test('fails closed when the schema contract is stale or changed', () {
    final temporaryDirectory = Directory.systemTemp.createTempSync(
      'moyeo-release-input-schema-',
    );
    addTearDown(() => temporaryDirectory.deleteSync(recursive: true));
    final modifiedSchema = File('${temporaryDirectory.path}/schema.json');
    final schema =
        jsonDecode(File(_schemaPath).readAsStringSync())
            as Map<String, dynamic>;
    final properties = schema['properties'] as Map<String, dynamic>;
    final native = properties['native'] as Map<String, dynamic>;
    final nativeProperties = native['properties'] as Map<String, dynamic>;
    final scheme = nativeProperties['scheme'] as Map<String, dynamic>;
    scheme['const'] = 'com.example.changed';
    modifiedSchema.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(schema),
    );

    final result = _runValidator(
      'test/fixtures/release_inputs_valid.json',
      schema: modifiedSchema.path,
    );

    expect(result.exitCode, isNot(0), reason: _output(result));
    expect(_output(result), contains('schema_contract'));
  });

  test('local release inputs are ignored and not tracked', () {
    final ignored = Process.runSync('git', <String>[
      'check-ignore',
      '-q',
      '.omo/release-inputs.local.json',
    ]);
    expect(ignored.exitCode, 0, reason: ignored.stderr);

    final tracked = Process.runSync('git', <String>[
      'ls-files',
      '--error-unmatch',
      '.omo/release-inputs.local.json',
    ]);
    expect(tracked.exitCode, isNot(0));
  });
}

ProcessResult _runValidator(String input, {String schema = _schemaPath}) {
  return Process.runSync('fvm', <String>[
    'dart',
    _scriptPath,
    '--schema',
    schema,
    '--input',
    input,
  ]);
}

Map<String, dynamic> _decodeOutput(ProcessResult result) {
  final lines = '${result.stdout}'.trim().split('\n');
  return jsonDecode(lines.last) as Map<String, dynamic>;
}

String _output(ProcessResult result) {
  return 'stdout: ${result.stdout}\nstderr: ${result.stderr}';
}
