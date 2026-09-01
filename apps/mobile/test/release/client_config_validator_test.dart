import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _script = 'scripts/ci/validate_client_config.dart';

void main() {
  test('safe synthetic defines produce redacted JSON', () {
    final result = _run('test/fixtures/client_config_valid.json');
    expect(result.exitCode, 0, reason: _output(result));
    final json = jsonDecode('${result.stdout}') as Map<String, dynamic>;
    expect(json['ok'], true);
    expect(json['defineCount'], 4);
    expect(json.containsKey('NEXT_PUBLIC_SUPABASE_ANON_KEY'), isFalse);
    expect(json.containsKey('KAKAO_NATIVE_APP_KEY'), isFalse);
  });

  test('missing required define fails with a stable redacted error', () {
    final result = _run('test/fixtures/client_config_missing_define.json');
    expect(result.exitCode, isNot(0), reason: _output(result));
    expect(_output(result), contains('missing_define'));
    expect(_output(result), isNot(contains('fixture.supabase.co')));
  });

  test('server secret field fails without echoing its value', () {
    final result = _run('test/fixtures/client_config_server_secret.json');
    expect(result.exitCode, isNot(0), reason: _output(result));
    expect(_output(result), contains('secret_field'));
    expect(
      _output(result),
      isNot(contains('synthetic-service-role-value-do-not-echo')),
    );
  });

  test('encoded legacy service-role JWT fails without echoing its payload', () {
    final result = _run('test/fixtures/client_config_legacy_service_role.json');
    expect(result.exitCode, isNot(0), reason: _output(result));
    expect(_output(result), contains('invalid_supabase_publishable_key'));
    expect(_output(result), isNot(contains('eyJyb2xlIjoic2VydmljZV9yb2xlIn0')));
  });

  test(
    'legacy JWT matrix accepts anon and rejects unsafe or malformed claims',
    () {
      const cases = <String, bool>{
        'test/fixtures/client_config_legacy_anon.json': true,
        'test/fixtures/client_config_legacy_anon_padded.json': true,
        'test/fixtures/client_config_legacy_anon_nested.json': true,
        'test/fixtures/client_config_legacy_malformed.json': false,
        'test/fixtures/client_config_legacy_missing_role.json': false,
        'test/fixtures/client_config_legacy_wrong_role.json': false,
        'test/fixtures/client_config_legacy_bad_padding.json': false,
        'test/fixtures/client_config_legacy_invalid_utf8.json': false,
      };

      for (final entry in cases.entries) {
        final result = _run(entry.key);
        if (entry.value) {
          expect(
            result.exitCode,
            0,
            reason: '${entry.key}: ${_output(result)}',
          );
          expect(jsonDecode('${result.stdout}')['ok'], true);
        } else {
          expect(
            result.exitCode,
            isNot(0),
            reason: '${entry.key}: ${_output(result)}',
          );
          expect(_output(result), contains('invalid_supabase_publishable_key'));
          expect(_output(result), isNot(contains('synthetic-signature')));
        }
      }
    },
  );

  test('duplicate legacy JWT claims fail without echoing payloads', () {
    const fixtures = <String>[
      'test/fixtures/client_config_legacy_duplicate_role.json',
      'test/fixtures/client_config_legacy_duplicate_wrong_type.json',
      'test/fixtures/client_config_legacy_duplicate_escaped_role.json',
      'test/fixtures/client_config_legacy_duplicate_nested.json',
    ];

    for (final fixture in fixtures) {
      final result = _run(fixture);
      expect(result.exitCode, isNot(0), reason: '$fixture: ${_output(result)}');
      expect(_output(result), contains('invalid_supabase_publishable_key'));
      expect(_output(result), isNot(contains('synthetic-signature')));
    }
  });

  test('depth, payload-size, and Unicode bounds fail closed in the CLI', () {
    final cases = <String, bool>{
      _legacyJwt(_nestedPayload(31)): true,
      _legacyJwt(_nestedPayload(32)): false,
      _legacyJwt(_sizedPayload(4096)): true,
      _legacyJwt(_sizedPayload(4097)): false,
      _legacyJwt(_sizedPayload(8192)): false,
      _legacyJwt(r'{"role":"anon","x":"\uD800"}'): false,
      _legacyJwt(r'{"role":"anon","x":"\uDC00"}'): false,
      _legacyJwt(r'{"role":"anon","x":"\uDC00\uD800"}'): false,
      _legacyJwt(r'{"role":"anon","x":"\uD800\u0061"}'): false,
      _legacyJwt(r'{"role":"anon","x":"\uD834\uDD1E"}'): true,
    };

    for (final entry in cases.entries) {
      final result = _runDefines(entry.key);
      if (entry.value) {
        expect(result.exitCode, 0, reason: _output(result));
        expect(jsonDecode('${result.stdout}')['ok'], true);
      } else {
        expect(result.exitCode, isNot(0), reason: _output(result));
        expect(_output(result), contains('invalid_supabase_publishable_key'));
        expect(_output(result), isNot(contains('synthetic-signature')));
      }
    }
  });

  test('malformed defines fail with a parsed redacted error', () {
    final result = _run('test/fixtures/release_inputs_malformed.json');
    expect(result.exitCode, 65, reason: _output(result));
    expect(_output(result), contains('malformed_input'));
    expect(_output(result), isNot(contains('com.beomseok.moyeo')));
  });

  test(
    'pubspec no longer packages .env and mobile config has no web origin',
    () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('- .env')));
      final config = File('lib/core/config.dart').readAsStringSync();
      expect(config, isNot(contains('webBaseUrl')));
      expect(config, isNot(contains('tripInviteWebUrl')));
      expect(config, isNot(contains('vercel.app')));
    },
  );
}

ProcessResult _run(String fixture) {
  return Process.runSync('fvm', <String>[
    'dart',
    _script,
    '--defines',
    fixture,
  ]);
}

ProcessResult _runDefines(String publishableKey) {
  final fixture = File('test/fixtures/.client_config_generated.json');
  fixture.writeAsStringSync(
    jsonEncode(<String, String>{
      'NEXT_PUBLIC_SUPABASE_URL': 'https://fixture.supabase.co',
      'NEXT_PUBLIC_SUPABASE_ANON_KEY': publishableKey,
      'MOYEO_NATIVE_SCHEME': 'com.beomseok.moyeo',
    }),
  );
  try {
    return _run(fixture.path);
  } finally {
    if (fixture.existsSync()) fixture.deleteSync();
  }
}

String _legacyJwt(String payload) {
  final encoded = base64Url.encode(utf8.encode(payload)).replaceAll('=', '');
  return 'eyJhbGciOiJIUzI1NiJ9.$encoded.synthetic-signature';
}

String _nestedPayload(int nesting) {
  final opening = List.filled(nesting, '{"x":').join();
  final closing = List.filled(nesting, '}').join();
  return '{"role":"anon","nested":$opening null$closing}';
}

String _sizedPayload(int bytes) {
  const prefix = '{"role":"anon","f":"';
  const suffix = '"}';
  final fillerLength = bytes - utf8.encode(prefix).length - suffix.length;
  if (fillerLength < 0) throw ArgumentError.value(bytes);
  return '$prefix${'x' * fillerLength}$suffix';
}

String _output(ProcessResult result) =>
    'stdout: ${result.stdout}\nstderr: ${result.stderr}';
