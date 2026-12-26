import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:moyeo/core/config.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/presentation/auth/viewmodels/apple_login_viewmodel.dart';
import 'package:moyeo/presentation/auth/viewmodels/post_login_registrar.dart';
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

  test('non-iOS Google OAuth keeps the existing browser flow', () async {
    final result = await repository.signInWithGoogle();

    // The window is open, nobody is signed in yet.
    result.when(
      success: (authenticated) => expect(authenticated, isFalse),
      failure: (error) => fail('opening the window is not an error: $error'),
    );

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

  test('a browser that does not open is a failure', () async {
    launcher.launchResult = false;

    final result = await repository.signInWithGoogle();

    result.when(
      success: (_) => fail('nothing was opened'),
      failure: (error) => expect('$error', contains('로그인 화면을 열 수 없습니다')),
    );
  });

  test(
    'an open browser window neither registers push nor keeps loading',
    () async {
      final registrar = _CountingRegistrar();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(repository),
          postLoginRegistrarProvider.overrideWithValue(registrar),
        ],
      );
      addTearDown(container.dispose);
      final login = container.listen(appleLoginViewModelProvider, (_, _) {});

      // Closing the window sends nothing back: the screen must be free again.
      await container
          .read(appleLoginViewModelProvider.notifier)
          .signInWithGoogle();

      expect(registrar.calls, 0);
      expect(login.read().isLoading, isFalse);
      expect(login.read().feedback, isNull);
    },
  );

  group('iOS Google authentication session', () {
    test(
      'gateway requests a persistent system authentication session',
      () async {
        const channel = MethodChannel('flutter_web_auth_2');
        MethodCall? recordedCall;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              recordedCall = call;
              return '${Config.loginCallbackDeepLink}?code=fixture';
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );

        final callback = await const ASGoogleWebAuthSession().authenticate(
          Uri.parse('https://fixture.supabase.co/auth/v1/authorize'),
          Config.nativeScheme,
        );

        expect(callback.queryParameters['code'], 'fixture');
        expect(recordedCall?.method, 'authenticate');
        final arguments = recordedCall?.arguments as Map<Object?, Object?>;
        expect(arguments['callbackUrlScheme'], Config.nativeScheme);
        expect(
          (arguments['options'] as Map<Object?, Object?>)['preferEphemeral'],
          isFalse,
        );
      },
    );

    test(
      'valid callback exchanges PKCE exactly once and requires a session',
      () async {
        var exchanges = 0;
        final pkceClient = _pkceClientWith((request) async {
          exchanges += 1;
          expect(request.method, 'POST');
          expect(request.url.path, '/auth/v1/token');
          expect(request.url.queryParameters['grant_type'], 'pkce');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, containsPair('auth_code', 'auth-code'));
          expect(body['code_verifier'], isNotEmpty);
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
        addTearDown(pkceClient.dispose);
        var signedInEvents = 0;
        final signedIn = Completer<void>();
        final authSubscription = pkceClient.auth.onAuthStateChange.listen((
          state,
        ) {
          if (state.event == AuthChangeEvent.signedIn) {
            signedInEvents += 1;
            if (!signedIn.isCompleted) signedIn.complete();
          }
        });
        addTearDown(authSubscription.cancel);
        final webAuth = _RecordingGoogleWebAuthSession(
          callback: Uri.parse('${Config.loginCallbackDeepLink}?code=auth-code'),
        );
        final iosRepository = AuthRepository(
          client: pkceClient,
          googleWebAuthSession: webAuth,
          isIOSPlatform: () => true,
        );

        final result = await iosRepository.signInWithGoogle();
        await signedIn.future.timeout(const Duration(seconds: 1));

        result.when(
          success: (authenticated) => expect(authenticated, isTrue),
          failure: (error) => fail('expected session, got $error'),
        );
        expect(exchanges, 1);
        expect(signedInEvents, 1);
        expect(pkceClient.auth.currentSession, isNotNull);
        expect(webAuth.calls, 1);
        expect(webAuth.callbackSchemes.single, Config.nativeScheme);
        final parameters = webAuth.authorizationUrls.single.queryParameters;
        expect(parameters, containsPair('provider', 'google'));
        expect(
          parameters,
          containsPair('redirect_to', Config.loginCallbackDeepLink),
        );
        expect(parameters, containsPair('flow_type', 'pkce'));
        expect(launcher.launches, isEmpty);
        expect(launcher.closeCount, 0);
      },
    );

    test('user cancellation is quiet and never exchanges a code', () async {
      final pkceClient = _pkceClientWith(
        (request) async => fail('cancellation must not call ${request.url}'),
      );
      addTearDown(pkceClient.dispose);
      final iosRepository = AuthRepository(
        client: pkceClient,
        googleWebAuthSession: _RecordingGoogleWebAuthSession(
          error: PlatformException(code: 'CANCELED'),
        ),
        isIOSPlatform: () => true,
      );

      final result = await iosRepository.signInWithGoogle();

      result.when(
        success: (authenticated) => expect(authenticated, isFalse),
        failure: (error) => fail('cancellation must be quiet: $error'),
      );
      expect(pkceClient.auth.currentSession, isNull);
    });

    for (final callback in <Uri>[
      Uri.parse('other.scheme://login-callback?code=auth-code'),
      Uri.parse('${Config.nativeScheme}://other-host?code=auth-code'),
      Uri.parse(Config.loginCallbackDeepLink),
      Uri.parse('${Config.loginCallbackDeepLink}?code=%20%20'),
      Uri.parse('${Config.loginCallbackDeepLink}?code=one&code=two'),
      Uri.parse('${Config.loginCallbackDeepLink}?code=one#code=two'),
      Uri.parse('${Config.loginCallbackDeepLink}?error=access_denied'),
      Uri.parse('${Config.loginCallbackDeepLink}?error_code=provider_failure'),
      Uri.parse('${Config.loginCallbackDeepLink}#error=access_denied'),
      Uri.parse('${Config.loginCallbackDeepLink}/?code=auth-code'),
      Uri.parse('${Config.loginCallbackDeepLink}:443?code=auth-code'),
      Uri.parse('${Config.nativeScheme}://user@login-callback?code=auth-code'),
    ]) {
      test('rejects invalid callback ${callback.toString()}', () async {
        final pkceClient = _pkceClientWith(
          (request) async =>
              fail('invalid callback must not call ${request.url}'),
        );
        addTearDown(pkceClient.dispose);
        final iosRepository = AuthRepository(
          client: pkceClient,
          googleWebAuthSession: _RecordingGoogleWebAuthSession(
            callback: callback,
          ),
          isIOSPlatform: () => true,
        );

        final result = await iosRepository.signInWithGoogle();

        result.when(
          success: (_) => fail('invalid callback must fail'),
          failure: (error) => expect(error, isA<Exception>()),
        );
        expect(pkceClient.auth.currentSession, isNull);
      });
    }

    test('exchange failure remains a real failure and runs once', () async {
      var exchanges = 0;
      final pkceClient = _pkceClientWith((request) async {
        exchanges += 1;
        return http.Response(
          jsonEncode({'message': 'authorization code rejected'}),
          400,
          headers: {'content-type': 'application/json'},
        );
      });
      addTearDown(pkceClient.dispose);
      final iosRepository = AuthRepository(
        client: pkceClient,
        googleWebAuthSession: _RecordingGoogleWebAuthSession(
          callback: Uri.parse(
            '${Config.loginCallbackDeepLink}?code=rejected-code',
          ),
        ),
        isIOSPlatform: () => true,
      );

      final result = await iosRepository.signInWithGoogle();

      result.when(
        success: (_) => fail('rejected exchange must fail'),
        failure: (error) => expect(error, isA<Exception>()),
      );
      expect(exchanges, 1);
      expect(pkceClient.auth.currentSession, isNull);
    });

    test(
      'a callback is not success when exchange returns no session',
      () async {
        var exchanges = 0;
        final pkceClient = _pkceClientWith((request) async {
          exchanges += 1;
          return http.Response(
            jsonEncode({'user': _userJson}),
            200,
            headers: {'content-type': 'application/json'},
          );
        });
        addTearDown(pkceClient.dispose);
        final iosRepository = AuthRepository(
          client: pkceClient,
          googleWebAuthSession: _RecordingGoogleWebAuthSession(
            callback: Uri.parse(
              '${Config.loginCallbackDeepLink}?code=auth-code',
            ),
          ),
          isIOSPlatform: () => true,
        );

        final result = await iosRepository.signInWithGoogle();

        result.when(
          success: (_) => fail('missing session must fail'),
          failure: (error) => expect(error, isA<Exception>()),
        );
        expect(exchanges, 1);
        expect(pkceClient.auth.currentSession, isNull);
      },
    );
  });

  group('Kakao SDK route', () {
    test('연령 제한과 사유가 없는 거절은 사용자 취소가 아니다', () async {
      for (final description in ['Not allowed under age 14', null]) {
        final denied = AuthRepository(
          client: client,
          kakaoLogin:
              () async =>
                  throw kakao.KakaoAuthException(
                    kakao.AuthErrorCause.accessDenied,
                    description,
                  ),
        );

        final result = await denied.signInWithKakao();

        result.when(
          success: (_) => fail('거절 사유: $description'),
          failure: (error) => expect(error, isA<Exception>()),
        );
      }
    });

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

SupabaseClient _pkceClientWith(MockClientHandler handler) => SupabaseClient(
  'https://fixture.supabase.co',
  'fixture-anon-key',
  authOptions: AuthClientOptions(
    autoRefreshToken: false,
    authFlowType: AuthFlowType.pkce,
    pkceAsyncStorage: _MemoryAuthStorage(),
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

class _MemoryAuthStorage extends GotrueAsyncStorage {
  final _values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _values[key];

  @override
  Future<void> removeItem({required String key}) async {
    _values.remove(key);
  }

  @override
  Future<void> setItem({required String key, required String value}) async {
    _values[key] = value;
  }
}

class _RecordingGoogleWebAuthSession implements GoogleWebAuthSession {
  _RecordingGoogleWebAuthSession({this.callback, this.error});

  final Uri? callback;
  final Object? error;
  final authorizationUrls = <Uri>[];
  final callbackSchemes = <String>[];
  var calls = 0;

  @override
  Future<Uri> authenticate(Uri authorizationUrl, String callbackScheme) async {
    calls += 1;
    authorizationUrls.add(authorizationUrl);
    callbackSchemes.add(callbackScheme);
    final failure = error;
    if (failure != null) throw failure;
    return callback!;
  }
}

class _LaunchRecord {
  const _LaunchRecord(this.url, this.options);

  final LaunchOptions options;
  final String url;
}

class _CountingRegistrar implements PostLoginRegistrar {
  int calls = 0;

  @override
  Future<void> register() async => calls++;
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
