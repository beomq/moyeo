import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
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
    client = _clientWith((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/auth/v1/user');
      return http.Response(
        jsonEncode(_userJson),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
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

  group('Kakao SDK route', () {
    for (final installed in [true, false]) {
      test(
        'native cancellation exits quietly (Talk installed: $installed)',
        () async {
          var accountCalls = 0;
          final sdkLogin = KakaoSdkLogin(
            isTalkInstalled: () async => installed,
            loginWithTalk:
                () async => throw PlatformException(code: 'CANCELED'),
            loginWithAccount: () async {
              accountCalls += 1;
              throw PlatformException(code: 'CANCELED');
            },
          );
          final cancellationRepository = AuthRepository(
            client: client,
            kakaoLogin: sdkLogin.call,
          );

          final result = await cancellationRepository.signInWithKakao();

          result.when(
            success: (authenticated) => expect(authenticated, isFalse),
            failure: (_) => fail('native cancellation must be quiet'),
          );
          expect(accountCalls, installed ? 0 : 1);
          expect(launcher.launches, isEmpty);
          expect(client.auth.currentSession, isNull);
        },
      );
    }

    test('installed KakaoTalk uses Talk without requesting Account', () async {
      var talkCalls = 0;
      var accountCalls = 0;
      final login = KakaoSdkLogin(
        isTalkInstalled: () async => true,
        loginWithTalk: () async {
          talkCalls += 1;
          return _token();
        },
        loginWithAccount: () async {
          accountCalls += 1;
          return _token();
        },
      );

      await login();

      expect(talkCalls, 1);
      expect(accountCalls, 0);
    });

    test('absent KakaoTalk uses SDK Account without requesting Talk', () async {
      var talkCalls = 0;
      var accountCalls = 0;
      final login = KakaoSdkLogin(
        isTalkInstalled: () async => false,
        loginWithTalk: () async {
          talkCalls += 1;
          return _token();
        },
        loginWithAccount: () async {
          accountCalls += 1;
          return _token();
        },
      );

      await login();

      expect(talkCalls, 0);
      expect(accountCalls, 1);
    });

    test('Talk cancellation terminates without Account or OAuth', () async {
      var accountCalls = 0;
      final sdkLogin = KakaoSdkLogin(
        isTalkInstalled: () async => true,
        loginWithTalk:
            () async =>
                throw kakao.KakaoClientException(
                  kakao.ClientErrorCause.cancelled,
                  'cancelled fixture',
                ),
        loginWithAccount: () async {
          accountCalls += 1;
          return _token();
        },
      );
      final cancellationRepository = AuthRepository(
        client: client,
        kakaoLogin: sdkLogin.call,
      );

      final result = await cancellationRepository.signInWithKakao();

      result.when(
        success: (authenticated) => expect(authenticated, isFalse),
        failure: (error) => fail('cancellation must be quiet, got $error'),
      );
      expect(accountCalls, 0);
      expect(launcher.launches, isEmpty);
      expect(client.auth.currentSession, isNull);
    });

    test('non-cancellation Talk failure uses SDK Account fallback', () async {
      var accountCalls = 0;
      final login = KakaoSdkLogin(
        isTalkInstalled: () async => true,
        loginWithTalk: () async => throw StateError('Talk launch failed'),
        loginWithAccount: () async {
          accountCalls += 1;
          return _token();
        },
      );

      final token = await login();

      expect(token.idToken, 'fixture-id-token');
      expect(accountCalls, 1);
    });
  });

  test(
    'missing or blank Kakao ID token is a clear failure without OAuth',
    () async {
      for (final idToken in <String?>[null, '', '   ']) {
        final missingTokenRepository = AuthRepository(
          client: client,
          kakaoLogin: () async => _token(idToken: idToken),
        );

        final result = await missingTokenRepository.signInWithKakao();

        result.when(
          success: (_) => fail('missing ID token must fail'),
          failure: (error) => expect(error, isA<Exception>()),
        );
      }
      expect(launcher.launches, isEmpty);
      expect(client.auth.currentSession, isNull);
    },
  );

  test('Kakao SDK failure is reported without opening OAuth', () async {
    final failedRepository = AuthRepository(
      client: client,
      kakaoLogin: () async => throw StateError('SDK route failed'),
    );

    final result = await failedRepository.signInWithKakao();

    result.when(
      success: (_) => fail('SDK failure must not report success'),
      failure: (error) => expect(error, isA<Exception>()),
    );
    expect(launcher.launches, isEmpty);
    expect(client.auth.currentSession, isNull);
  });

  test(
    'Kakao token exchange failure is reported without OAuth fallback',
    () async {
      final exchangeClient = _clientWith((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/auth/v1/token');
        expect(request.url.queryParameters['grant_type'], 'id_token');
        return http.Response(
          jsonEncode({'message': 'provider token rejected'}),
          400,
          headers: {'content-type': 'application/json'},
        );
      });
      addTearDown(exchangeClient.dispose);
      final exchangeRepository = AuthRepository(
        client: exchangeClient,
        kakaoLogin: () async => _token(),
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

  test('Kakao reports success only after Supabase returns a session', () async {
    final exchangeClient = _clientWith((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/auth/v1/token');
      expect(request.url.queryParameters['grant_type'], 'id_token');
      final payload = jsonDecode(request.body);
      expect(payload, containsPair('provider', 'kakao'));
      expect(payload, containsPair('id_token', 'fixture-id-token'));
      expect(payload, containsPair('access_token', 'fixture-access-token'));
      return http.Response(
        jsonEncode({
          'access_token': 'supabase-access-token',
          'expires_in': 3600,
          'refresh_token': 'supabase-refresh-token',
          'token_type': 'bearer',
          'user': _userJson,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    addTearDown(exchangeClient.dispose);
    final exchangeRepository = AuthRepository(
      client: exchangeClient,
      kakaoLogin: () async => _token(),
    );

    final result = await exchangeRepository.signInWithKakao();

    result.when(
      success: (authenticated) {
        expect(authenticated, isTrue);
        expect(exchangeClient.auth.currentSession, isNotNull);
      },
      failure: (error) => fail('expected session, got $error'),
    );
    expect(launcher.launches, isEmpty);
  });

  test('a token response without a session is not authentication', () async {
    final exchangeClient = _clientWith(
      (request) async => http.Response(
        jsonEncode({'user': _userJson}),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    addTearDown(exchangeClient.dispose);
    final exchangeRepository = AuthRepository(
      client: exchangeClient,
      kakaoLogin: () async => _token(),
    );

    final result = await exchangeRepository.signInWithKakao();

    result.when(
      success: (_) => fail('a missing session must not report success'),
      failure: (error) => expect(error, isA<Exception>()),
    );
    expect(exchangeClient.auth.currentSession, isNull);
    expect(launcher.launches, isEmpty);
  });

  test('OAuth callback dismisses the in-app browser', () async {
    await repository.signInWithGoogle();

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

const _userJson = <String, Object?>{
  'id': 'oauth-user',
  'app_metadata': <String, Object?>{},
  'user_metadata': <String, Object?>{},
  'aud': 'authenticated',
  'created_at': '2026-01-01T00:00:00Z',
};

SupabaseClient _clientWith(MockClientHandler handler) => SupabaseClient(
  'https://fixture.supabase.co',
  'fixture-anon-key',
  authOptions: const AuthClientOptions(
    autoRefreshToken: false,
    authFlowType: AuthFlowType.implicit,
  ),
  httpClient: MockClient(handler),
);

kakao.OAuthToken _token({String? idToken = 'fixture-id-token'}) =>
    kakao.OAuthToken(
      'fixture-access-token',
      DateTime(2026, 1, 1),
      null,
      null,
      const [],
      idToken: idToken,
    );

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
