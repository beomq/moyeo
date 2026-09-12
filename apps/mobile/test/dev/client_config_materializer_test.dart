import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/flutter_sdk.dart';

void main() {
  test(
    'materializes only client-safe defines for a normal development launch',
    () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'moyeo-client-config-',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));
      final source = File('${tempDirectory.path}/source.env');
      final output = File('${tempDirectory.path}/client-config.json');
      await source.writeAsString('''
NEXT_PUBLIC_SUPABASE_URL=https://fixture.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=sb_publishable_fixture_key
SUPABASE_SERVICE_ROLE_KEY=synthetic-server-only-value
''');

      final result = await Process.run(flutterDartExecutable, <String>[
        'scripts/dev/materialize_client_config.dart',
        '--source',
        source.path,
        '--output',
        output.path,
      ]);

      expect(
        result.exitCode,
        0,
        reason: 'development config should be materialized: ${result.stderr}',
      );
      final decoded = jsonDecode(await output.readAsString());
      expect(decoded, <String, Object>{
        'NEXT_PUBLIC_SUPABASE_URL': 'https://fixture.supabase.co',
        'NEXT_PUBLIC_SUPABASE_ANON_KEY': 'sb_publishable_fixture_key',
        'MOYEO_NATIVE_SCHEME': 'com.beomseok.moyeo',
      });
      expect(
        await output.readAsString(),
        isNot(contains('SUPABASE_SERVICE_ROLE_KEY')),
      );
      expect(result.stdout, isNot(contains('fixture.supabase.co')));
      expect(result.stdout, isNot(contains('sb_publishable_fixture_key')));
    },
  );

  test(
    'materializes the iOS Kakao callback scheme without logging it',
    () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'moyeo-ios-kakao-config-',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));
      final source = File('${tempDirectory.path}/source.env');
      final output = File('${tempDirectory.path}/KakaoConfig.xcconfig');
      await source.writeAsString('''
KAKAO_NATIVE_APP_KEY=fixtureNativeKey
SUPABASE_SERVICE_ROLE_KEY=synthetic-server-only-value
''');

      final result = await Process.run(flutterDartExecutable, <String>[
        'scripts/dev/materialize_ios_kakao_config.dart',
        '--source',
        source.path,
        '--output',
        output.path,
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        await output.readAsString(),
        'KAKAO_URL_SCHEME=kakaofixtureNativeKey\n',
      );
      expect(result.stdout, isNot(contains('fixtureNativeKey')));
      expect(result.stdout, isNot(contains('synthetic-server-only-value')));
    },
  );

  test('rejects iOS Kakao config when the native key is absent', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'moyeo-ios-kakao-config-missing-',
    );
    addTearDown(() => tempDirectory.delete(recursive: true));
    final source = File('${tempDirectory.path}/source.env');
    final output = File('${tempDirectory.path}/KakaoConfig.xcconfig');
    await source.writeAsString(
      'NEXT_PUBLIC_SUPABASE_URL=https://fixture.supabase.co\n',
    );

    final result = await Process.run(
      flutterDartExecutable,
      <String>[
        'scripts/dev/materialize_ios_kakao_config.dart',
        '--source',
        source.path,
        '--output',
        output.path,
      ],
      environment: <String, String>{'KAKAO_NATIVE_APP_KEY': ''},
    );

    expect(result.exitCode, isNonZero);
    expect(output.existsSync(), isFalse);
    expect(result.stderr, contains('missing_kakao_native_key'));
  });

  test('prefers the CI Kakao key over a local placeholder', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'moyeo-ios-kakao-config-ci-',
    );
    addTearDown(() => tempDirectory.delete(recursive: true));
    final source = File('${tempDirectory.path}/source.env');
    final output = File('${tempDirectory.path}/KakaoConfig.xcconfig');
    await source.writeAsString('KAKAO_NATIVE_APP_KEY=your-key-here\n');

    final result = await Process.run(
      flutterDartExecutable,
      <String>[
        'scripts/dev/materialize_ios_kakao_config.dart',
        '--source',
        source.path,
        '--output',
        output.path,
      ],
      environment: <String, String>{
        'KAKAO_NATIVE_APP_KEY': 'productionNativeKey',
      },
    );

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      await output.readAsString(),
      'KAKAO_URL_SCHEME=kakaoproductionNativeKey\n',
    );
    expect(result.stdout, isNot(contains('productionNativeKey')));
  });
}
