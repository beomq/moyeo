import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:moyeo/core/config.dart';

// Keep these expected limits local so the pre-fix parser can compile and
// produce a genuine behavioral RED before production exports are added.
const _expectedMaxLegacyJwtJsonDepth = 32;
const _expectedMaxLegacyJwtPayloadBytes = 4096;
const _expectedMaxLegacyJwtEncodedSegmentLength = 8192;

void main() {
  const valid = ClientConfig(
    supabaseUrl: 'https://fixture.supabase.co',
    supabasePublishableKey: 'sb_publishable_fixture_key',
    nativeScheme: Config.nativeScheme,
    kakaoNativeAppKey: 'fixture-kakao-key',
  );

  test('accepts a safe synthetic client configuration', () {
    expect(valid.validated(), same(valid));
  });

  test('characterizes valid fixture getters without printing values', () {
    expect(valid.supabaseUrl, startsWith('https://'));
    expect(valid.supabasePublishableKey, startsWith('sb_publishable_'));
    expect(valid.nativeScheme, Config.nativeScheme);
    expect(valid.kakaoNativeAppKey, isNotEmpty);
  });

  test('compile-time Config getters accept the safe define fixture', () {
    final config = Config.current;
    // The regular repository test command intentionally omits release values;
    // the dedicated characterization invocation supplies synthetic defines.
    if (config.supabaseUrl.isEmpty) return;
    expect(config.supabaseUrl, startsWith('https://'));
    expect(config.supabasePublishableKey, startsWith('sb_publishable_'));
    expect(config.nativeScheme, Config.nativeScheme);
  });

  test('rejects missing or malformed required values', () {
    final cases = <ClientConfig>[
      const ClientConfig(
        supabaseUrl: '',
        supabasePublishableKey: 'sb_publishable_fixture_key',
        nativeScheme: Config.nativeScheme,
      ),
      const ClientConfig(
        supabaseUrl: 'http://fixture.supabase.co',
        supabasePublishableKey: 'sb_publishable_fixture_key',
        nativeScheme: Config.nativeScheme,
      ),
      const ClientConfig(
        supabaseUrl: 'https://fixture.supabase.co',
        supabasePublishableKey: 'not-a-publishable-key',
        nativeScheme: Config.nativeScheme,
      ),
      const ClientConfig(
        supabaseUrl: 'https://fixture.supabase.co',
        supabasePublishableKey: 'sb_publishable_fixture_key',
        nativeScheme: 'io.moyeo',
      ),
    ];

    for (final config in cases) {
      expect(
        config.validated,
        throwsA(isA<ConfigException>()),
        reason: 'invalid fixture should fail closed',
      );
    }
  });

  test('production validation continues to reject local HTTP endpoints', () {
    const config = ClientConfig(
      supabaseUrl: 'http://127.0.0.1:56321',
      supabasePublishableKey: 'sb_publishable_fixture_key',
      nativeScheme: Config.nativeScheme,
    );

    expect(config.validated, throwsA(isA<ConfigException>()));
  });

  test('local preview validation is debug-only and exact-loopback-only', () {
    const exactLocal = ClientConfig(
      supabaseUrl: 'http://127.0.0.1:56321',
      supabasePublishableKey: 'sb_publishable_fixture_key',
      nativeScheme: Config.nativeScheme,
    );
    const wrongPort = ClientConfig(
      supabaseUrl: 'http://127.0.0.1:54321',
      supabasePublishableKey: 'sb_publishable_fixture_key',
      nativeScheme: Config.nativeScheme,
    );
    const nonLoopback = ClientConfig(
      supabaseUrl: 'http://192.168.0.10:56321',
      supabasePublishableKey: 'sb_publishable_fixture_key',
      nativeScheme: Config.nativeScheme,
    );

    expect(
      exactLocal.validatedForLocalPreview(isDebugBuild: true),
      same(exactLocal),
    );
    expect(
      () => exactLocal.validatedForLocalPreview(isDebugBuild: false),
      throwsA(isA<ConfigException>()),
    );
    expect(
      () => wrongPort.validatedForLocalPreview(isDebugBuild: true),
      throwsA(isA<ConfigException>()),
    );
    expect(
      () => nonLoopback.validatedForLocalPreview(isDebugBuild: true),
      throwsA(isA<ConfigException>()),
    );
  });

  test('rejects server-only material in a client key', () {
    const config = ClientConfig(
      supabaseUrl: 'https://fixture.supabase.co',
      supabasePublishableKey: 'sb_publishable_service_role_key',
      nativeScheme: Config.nativeScheme,
    );

    expect(config.validated, throwsA(isA<ConfigException>()));
  });

  test('rejects an encoded legacy service-role JWT client key', () {
    const config = ClientConfig(
      supabaseUrl: 'https://fixture.supabase.co',
      supabasePublishableKey:
          'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.synthetic-signature',
      nativeScheme: Config.nativeScheme,
    );

    expect(config.validated, throwsA(isA<ConfigException>()));
  });

  test('accepts only a decoded legacy anon role', () {
    const accepted = <String>[
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiIsIngiOiLimIMifQ==.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiIsIm1ldGEiOnsieCI6WzEsdHJ1ZSxudWxsLHsieSI6Im9rIn1dfX0.synthetic-signature',
    ];
    const rejected = <String>[
      'eyJhbGciOiJIUzI1NiJ9.not*base64.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.e30.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYXV0aGVudGljYXRlZCJ9.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9=.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.__4=.synthetic-signature',
    ];

    for (final key in accepted) {
      final config = ClientConfig(
        supabaseUrl: 'https://fixture.supabase.co',
        supabasePublishableKey: key,
        nativeScheme: Config.nativeScheme,
      );
      expect(config.validated, returnsNormally, reason: 'anon key should pass');
    }
    for (final key in rejected) {
      final config = ClientConfig(
        supabaseUrl: 'https://fixture.supabase.co',
        supabasePublishableKey: key,
        nativeScheme: Config.nativeScheme,
      );
      expect(
        config.validated,
        throwsA(isA<ConfigException>()),
        reason: 'non-client JWT should fail closed',
      );
    }
  });

  test('rejects duplicate decoded keys in legacy JWT objects', () {
    const duplicateKeys = <String>[
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIiwicm9sZSI6ImFub24ifQ.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoxMjMsInJvbGUiOiJhbm9uIn0.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIiwiXHUwMDcyb2xlIjoiYW5vbiJ9.synthetic-signature',
      'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiIsIm1ldGEiOnsieCI6MSwieCI6Mn19.synthetic-signature',
    ];

    for (final key in duplicateKeys) {
      final config = ClientConfig(
        supabaseUrl: 'https://fixture.supabase.co',
        supabasePublishableKey: key,
        nativeScheme: Config.nativeScheme,
      );
      expect(
        config.validated,
        throwsA(isA<ConfigException>()),
        reason: 'duplicate object key should fail closed',
      );
    }
  });

  test('bounds JWT depth and encoded/decoded payload sizes', () {
    final atDepth = _legacyJwt(
      _nestedPayload(_expectedMaxLegacyJwtJsonDepth - 1),
    );
    final overDepth = _legacyJwt(
      _nestedPayload(_expectedMaxLegacyJwtJsonDepth),
    );
    final atPayloadBytes = _legacyJwt(
      _sizedPayload(_expectedMaxLegacyJwtPayloadBytes),
    );
    final overPayloadBytes = _legacyJwt(
      _sizedPayload(_expectedMaxLegacyJwtPayloadBytes + 1),
    );
    final overEncodedSegment = _legacyJwt(
      _sizedPayload(_expectedMaxLegacyJwtEncodedSegmentLength),
    );

    expect(_configFor(atDepth).validated, returnsNormally);
    expect(_configFor(overDepth).validated, throwsA(isA<ConfigException>()));
    expect(_configFor(atPayloadBytes).validated, returnsNormally);
    expect(
      _configFor(overPayloadBytes).validated,
      throwsA(isA<ConfigException>()),
    );
    expect(
      _configFor(overEncodedSegment).validated,
      throwsA(isA<ConfigException>()),
    );
  });

  test('enforces Unicode scalar pairs in JSON strings', () {
    const rejected = <String>[
      r'{"role":"anon","x":"\uD800"}',
      r'{"role":"anon","x":"\uDC00"}',
      r'{"role":"anon","x":"\uDC00\uD800"}',
      r'{"role":"anon","x":"\uD800\u0061"}',
    ];
    const accepted = r'{"role":"anon","x":"\uD834\uDD1E"}';

    for (final payload in rejected) {
      expect(
        _configFor(_legacyJwt(payload)).validated,
        throwsA(isA<ConfigException>()),
        reason: 'invalid Unicode scalar sequence should fail closed',
      );
    }
    expect(_configFor(_legacyJwt(accepted)).validated, returnsNormally);
  });

  test('shared invite links use the verified canonical HTTPS origin', () {
    expect(
      Config.tripInviteDeepLink('abcdefghijklmnopqrstuv'),
      'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
    );
  });

  test('builds the gated canonical HTTPS invite contract', () {
    expect(
      Config.tripInviteHttpsLink('abcdefghijklmnopqrstuv'),
      'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
    );
  });

  test('OAuth callback uses the canonical native scheme', () {
    expect(Config.loginCallbackDeepLink, 'com.beomseok.moyeo://login-callback');
  });
}

ClientConfig _configFor(String key) {
  return ClientConfig(
    supabaseUrl: 'https://fixture.supabase.co',
    supabasePublishableKey: key,
    nativeScheme: Config.nativeScheme,
  );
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
