import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:moyeo/core/config.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SupabaseClient client;
  late AuthRepository repository;
  late _RecordingUrlLauncher launcher;
  late UrlLauncherPlatform originalLauncher;

  setUp(() {
    originalLauncher = UrlLauncherPlatform.instance;
    launcher = _RecordingUrlLauncher();
    UrlLauncherPlatform.instance = launcher;
    client = SupabaseClient(
      'https://fixture.supabase.co',
      'fixture-anon-key',
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/auth/v1/user');
        return http.Response(
          jsonEncode({
            'id': 'oauth-user',
            'app_metadata': <String, Object?>{},
            'user_metadata': <String, Object?>{},
            'aud': 'authenticated',
            'created_at': '2026-01-01T00:00:00Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    repository = AuthRepository(client: client);
  });

  tearDown(() {
    client.dispose();
    UrlLauncherPlatform.instance = originalLauncher;
  });

  test('Google OAuth opens in the in-app browser', () async {
    await repository.signInWithGoogle();

    expect(launcher.launches, hasLength(1));
    expect(
      launcher.launches.single.options.mode,
      PreferredLaunchMode.inAppBrowserView,
    );
    expect(
      Uri.parse(launcher.launches.single.url).queryParameters,
      containsPair('provider', 'google'),
    );
  });

  test('Kakao SDK failure launches OAuth without claiming a session', () async {
    final result = await repository.signInWithKakao();

    result.when(
      success: (authenticated) => expect(authenticated, isFalse),
      failure: (error) => fail('expected OAuth launch, got $error'),
    );
    expect(launcher.launches, hasLength(1));
    expect(
      launcher.launches.single.options.mode,
      PreferredLaunchMode.inAppBrowserView,
    );
    expect(
      Uri.parse(launcher.launches.single.url).queryParameters,
      containsPair('provider', 'kakao'),
    );
  });

  test('Kakao fallback reports when no login screen can be opened', () async {
    launcher.launchResult = false;

    final result = await repository.signInWithKakao();

    result.when(
      success: (_) => fail('an unopened login screen must not report success'),
      failure: (error) => expect(error, isA<Exception>()),
    );
    expect(launcher.launches, hasLength(1));
    expect(client.auth.currentSession, isNull);
  });

  test(
    'Kakao token exchange failure is reported instead of hidden by OAuth',
    () async {
      final exchangeClient = SupabaseClient(
        'https://fixture.supabase.co',
        'fixture-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/auth/v1/token');
          expect(request.url.queryParameters['grant_type'], 'id_token');
          return http.Response(
            jsonEncode({'message': 'provider token rejected'}),
            400,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(exchangeClient.dispose);
      final exchangeRepository = AuthRepository(
        client: exchangeClient,
        kakaoLogin:
            () async => kakao.OAuthToken(
              'fixture-access-token',
              DateTime(2026, 1, 1),
              null,
              null,
              const [],
              idToken: 'fixture-id-token',
            ),
      );

      final result = await exchangeRepository.signInWithKakao();

      result.when(
        success:
            (_) => fail('a rejected token must not be reported as success'),
        failure:
            (error) =>
                expect(error.toString(), contains('provider token rejected')),
      );
      expect(launcher.launches, isEmpty);
      expect(exchangeClient.auth.currentSession, isNull);
    },
  );

  test('OAuth callback dismisses the in-app browser', () async {
    await repository.signInWithGoogle();

    // Subscribe to the exact close signal before the public callback API
    // stores the returned session and emits AuthChangeEvent.signedIn.
    final closed = launcher.nextClose;
    await client.auth.getSessionFromUrl(
      Uri.parse(
        '${Config.loginCallbackDeepLink}#access_token=fixture-access-token'
        '&expires_in=3600&refresh_token=fixture-refresh-token'
        '&token_type=bearer',
      ),
    );

    await closed.timeout(const Duration(seconds: 1));
    expect(launcher.closeCount, 1);
  });
}

class _LaunchRecord {
  const _LaunchRecord(this.url, this.options);

  final LaunchOptions options;
  final String url;
}

class _RecordingUrlLauncher extends UrlLauncherPlatform {
  final launches = <_LaunchRecord>[];
  var closeCount = 0;
  var launchResult = true;
  Completer<void> _nextClose = Completer<void>();

  @override
  LinkDelegate? get linkDelegate => null;

  Future<void> get nextClose => _nextClose.future;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launches.add(_LaunchRecord(url, options));
    return launchResult;
  }

  @override
  Future<void> closeWebView() async {
    closeCount += 1;
    _nextClose.complete();
    _nextClose = Completer<void>();
  }
}
