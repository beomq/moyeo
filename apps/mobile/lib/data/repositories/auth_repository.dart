import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/datasources/apple_profile_name_writer.dart';
import 'package:moyeo/data/datasources/apple_sign_in_data_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart' show closeInAppWebView;

typedef KakaoLogin = Future<kakao.OAuthToken> Function();
typedef KakaoTalkInstalled = Future<bool> Function();
typedef IOSPlatformCheck = bool Function();

abstract interface class GoogleWebAuthSession {
  Future<Uri> authenticate(Uri authorizationUrl, String callbackScheme);
}

class ASGoogleWebAuthSession implements GoogleWebAuthSession {
  const ASGoogleWebAuthSession();

  @override
  Future<Uri> authenticate(Uri authorizationUrl, String callbackScheme) async =>
      Uri.parse(
        await FlutterWebAuth2.authenticate(
          url: authorizationUrl.toString(),
          callbackUrlScheme: callbackScheme,
          options: const FlutterWebAuth2Options(preferEphemeral: false),
        ),
      );
}

bool _defaultIsIOSPlatform() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

Future<kakao.OAuthToken> _loginWithKakaoTalk() =>
    kakao.UserApi.instance.loginWithKakaoTalk();

Future<kakao.OAuthToken> _loginWithKakaoAccount() =>
    kakao.UserApi.instance.loginWithKakaoAccount();

bool _isKakaoCancellation(Object error) =>
    (error is PlatformException && error.code == 'CANCELED') ||
    (error is kakao.KakaoClientException &&
        error.reason == kakao.ClientErrorCause.cancelled) ||
    // access_denied also covers age restrictions, not just consent cancellation.
    (error is kakao.KakaoAuthException &&
        error.error == kakao.AuthErrorCause.accessDenied &&
        error.errorDescription == 'User denied access');

class KakaoSdkLogin {
  KakaoSdkLogin({
    KakaoTalkInstalled? isTalkInstalled,
    KakaoLogin? loginWithTalk,
    KakaoLogin? loginWithAccount,
  }) : _isTalkInstalled = isTalkInstalled ?? kakao.isKakaoTalkInstalled,
       _loginWithTalk = loginWithTalk ?? _loginWithKakaoTalk,
       _loginWithAccount = loginWithAccount ?? _loginWithKakaoAccount;

  final KakaoTalkInstalled _isTalkInstalled;
  final KakaoLogin _loginWithAccount;
  final KakaoLogin _loginWithTalk;

  Future<kakao.OAuthToken> call() async {
    if (!await _isTalkInstalled()) return _loginWithAccount();

    try {
      return await _loginWithTalk();
    } catch (error) {
      if (_isKakaoCancellation(error)) {
        rethrow;
      }
      return _loginWithAccount();
    }
  }
}

sealed class AppleAuthenticationResult {
  const AppleAuthenticationResult();
}

class AppleAuthenticated extends AppleAuthenticationResult {
  const AppleAuthenticated({
    required this.userId,
    required this.profileNameOutcome,
  });

  final AppleProfileNameWriteOutcome profileNameOutcome;
  final String userId;
}

class AppleAuthenticationCancelled extends AppleAuthenticationResult {
  const AppleAuthenticationCancelled();
}

class AppleAuthenticationFailed extends AppleAuthenticationResult {
  const AppleAuthenticationFailed(this.code);

  final AppleAuthenticationFailureCode code;
}

class AuthRepository {
  AuthRepository({
    SupabaseClient? client,
    PushNotificationHelper? push,
    AppleSignInDataSource? appleSignInDataSource,
    AppleProfileNameWriter? appleProfileNameWriter,
    Future<void> Function()? onSignedOut,
    KakaoLogin? kakaoLogin,
    GoogleWebAuthSession? googleWebAuthSession,
    IOSPlatformCheck? isIOSPlatform,
  }) : this._(
         client ?? Supabase.instance.client,
         push,
         appleSignInDataSource,
         appleProfileNameWriter,
         onSignedOut,
         kakaoLogin,
         googleWebAuthSession,
         isIOSPlatform,
       );

  AuthRepository._(
    SupabaseClient client,
    this._push,
    AppleSignInDataSource? appleSignInDataSource,
    AppleProfileNameWriter? appleProfileNameWriter,
    Future<void> Function()? onSignedOut,
    KakaoLogin? kakaoLogin,
    GoogleWebAuthSession? googleWebAuthSession,
    IOSPlatformCheck? isIOSPlatform,
  ) : _client = client,
      _appleSignInDataSource =
          appleSignInDataSource ??
          AppleSignInDataSource(
            credentialGateway: SignInWithAppleCredentialGateway(),
            idTokenAuthenticator: SupabaseAppleIdTokenAuthenticator(client),
          ),
      _appleProfileNameWriter =
          appleProfileNameWriter ??
          AppleProfileNameWriter(store: SupabaseAppleProfileNameStore(client)),
      _onSignedOut = onSignedOut,
      _kakaoLogin = kakaoLogin ?? KakaoSdkLogin().call,
      _googleWebAuthSession =
          googleWebAuthSession ?? const ASGoogleWebAuthSession(),
      _isIOSPlatform = isIOSPlatform ?? _defaultIsIOSPlatform;

  final AppleProfileNameWriter _appleProfileNameWriter;
  final AppleSignInDataSource _appleSignInDataSource;
  final SupabaseClient _client;
  final PushNotificationHelper? _push;
  final Future<void> Function()? _onSignedOut;
  final GoogleWebAuthSession _googleWebAuthSession;
  final IOSPlatformCheck _isIOSPlatform;
  final KakaoLogin _kakaoLogin;
  StreamSubscription<AuthState>? _oauthReturnSubscription;
  var _oauthBrowserOpen = false;

  // 현재 사용자 세션 가져오기
  Session? get currentSession => _client.auth.currentSession;

  Future<Session> refreshSession() async {
    final response = await _client.auth.refreshSession();
    final session = response.session;
    if (session == null || session.isExpired) {
      throw AuthSessionMissingException();
    }
    return session;
  }

  // 현재 로그인한 사용자 정보
  User? get currentUser => _client.auth.currentUser;

  final _localLogout = StreamController<void>.broadcast(sync: true);

  // GoTrue can clear its session and then fail before publishing signedOut.
  // Normalize replayed events too: a newly attached router or viewer must not
  // resurrect that session, nor lose a newer login to an old request error.
  Stream<AuthState> get authStateChanges => Stream.multi((sink) {
    void reconcile([AuthState? event]) {
      final session = currentSession;
      if (event != null && identical(event.session, session)) {
        sink.add(event);
      } else {
        sink.add(
          AuthState(
            session == null
                ? AuthChangeEvent.signedOut
                : AuthChangeEvent.initialSession,
            session,
          ),
        );
      }
    }

    final local = _localLogout.stream.listen((_) => reconcile());
    final sdk = _client.auth.onAuthStateChange.listen(
      reconcile,
      onError: (Object error) {
        debugPrint('Auth stream failed: ${error.runtimeType}');
        reconcile();
      },
      onDone: () {
        unawaited(local.cancel());
        sink.close();
      },
    );
    sink.onCancel = () async {
      await local.cancel();
      await sdk.cancel();
    };
  }, isBroadcast: true);

  // OAuth exceptions may contain credentials or the callback URL. Only log
  // the fixed stage and the exception class, never its message or payload.
  void _logLoginFailure(String stage, Object error) {
    developer.log(
      '$stage failed: ${error.runtimeType}',
      name: 'moyeo.login',
      level: 900,
    );
  }

  // 1. Google OAuth Login
  Future<Result<bool, Exception>> signInWithGoogle() async {
    if (_isIOSPlatform()) return _signInWithGoogleAuthSession();

    try {
      await _launchOAuth(OAuthProvider.google);
      // An open window is not a login. One that finishes later arrives as an
      // auth event; one that is closed sends nothing back.
      return Result.success(currentSession != null);
    } on AuthException catch (error) {
      _logLoginFailure('google.launch', error);
      return Result.failure(Exception('구글 로그인 실패: ${error.message}'));
    } catch (error) {
      _logLoginFailure('google.launch', error);
      return Result.failure(Exception('구글 로그인 중 알 수 없는 오류 발생: $error'));
    }
  }

  Future<Result<bool, Exception>> _signInWithGoogleAuthSession() async {
    var stage = 'google.authorize';
    try {
      final oauth = await _client.auth.getOAuthSignInUrl(
        provider: OAuthProvider.google,
        redirectTo: Config.loginCallbackDeepLink,
      );
      stage = 'google.browser';
      final callback = await _googleWebAuthSession.authenticate(
        Uri.parse(oauth.url),
        Config.nativeScheme,
      );
      stage = 'google.callback';
      final code = _authorizationCodeFrom(callback);
      stage = 'google.exchange';
      final exchange = await _client.auth.exchangeCodeForSession(code);
      if (exchange.session.accessToken.trim().isEmpty) {
        _logLoginFailure(stage, AuthSessionMissingException());
        return Result.failure(Exception('구글 로그인 세션을 만들지 못했습니다.'));
      }
      return const Result.success(true);
    } on PlatformException catch (error) {
      if (error.code == 'CANCELED') return const Result.success(false);
      _logLoginFailure(stage, error);
      return Result.failure(Exception('구글 로그인 오류: ${error.code}'));
    } on AuthException catch (error) {
      _logLoginFailure(stage, error);
      return Result.failure(Exception('구글 로그인 실패: ${error.message}'));
    } catch (error) {
      _logLoginFailure(stage, error);
      return Result.failure(Exception('구글 로그인 중 알 수 없는 오류 발생: $error'));
    }
  }

  String _authorizationCodeFrom(Uri callback) {
    if (callback.scheme != Config.nativeScheme ||
        callback.host != 'login-callback' ||
        callback.userInfo.isNotEmpty ||
        callback.hasPort ||
        callback.path.isNotEmpty ||
        callback.fragment.isNotEmpty) {
      throw const AuthException('올바른 구글 로그인 응답을 받지 못했습니다.');
    }

    if (callback.queryParametersAll.keys.any(
      (key) => key == 'error' || key.startsWith('error_'),
    )) {
      throw const AuthException('구글 로그인 요청이 거절되었습니다.');
    }

    final codes = callback.queryParametersAll['code'] ?? const <String>[];
    if (codes.length != 1 || codes.single.trim().isEmpty) {
      throw const AuthException('구글 로그인 인증 코드를 받지 못했습니다.');
    }
    return codes.single;
  }

  // 2. Kakao SDK Login
  Future<Result<bool, Exception>> signInWithKakao() async {
    kakao.OAuthToken token;
    try {
      token = await _kakaoLogin();
    } catch (error) {
      if (_isKakaoCancellation(error)) {
        return const Result.success(false);
      }
      _logLoginFailure('kakao.authorize', error);
      return Result.failure(Exception('카카오 로그인 오류: $error'));
    }

    final idToken = token.idToken?.trim();
    if (idToken == null || idToken.isEmpty) {
      _logLoginFailure('kakao.missingIdToken', AuthSessionMissingException());
      return Result.failure(Exception('카카오 로그인에 필요한 인증 토큰을 받지 못했습니다.'));
    }

    try {
      final response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.kakao,
        idToken: idToken,
        accessToken: token.accessToken,
      );
      if (response.session == null) {
        _logLoginFailure('kakao.exchange', AuthSessionMissingException());
        return Result.failure(Exception('카카오 로그인 세션을 만들지 못했습니다.'));
      }
      return const Result.success(true);
    } on AuthException catch (error) {
      _logLoginFailure('kakao.exchange', error);
      return Result.failure(Exception('카카오 로그인 실패: ${error.message}'));
    } catch (error) {
      _logLoginFailure('kakao.exchange', error);
      return Result.failure(Exception('카카오 로그인 오류: $error'));
    }
  }

  Future<void> _launchOAuth(OAuthProvider provider) async {
    await _stopWaitingForOAuthReturn();
    _oauthBrowserOpen = true;
    _oauthReturnSubscription = _client.auth.onAuthStateChange.listen(
      _handleAuthState,
      onError: _handleAuthError,
    );
    try {
      final launched = await _client.auth.signInWithOAuth(
        provider,
        redirectTo: Config.loginCallbackDeepLink,
        authScreenLaunchMode: LaunchMode.inAppBrowserView,
      );
      if (!launched) {
        await _stopWaitingForOAuthReturn();
        throw const AuthException('로그인 화면을 열 수 없습니다. 잠시 후 다시 시도해 주세요.');
      }
    } catch (_) {
      await _stopWaitingForOAuthReturn();
      rethrow;
    }
  }

  void _handleAuthState(AuthState state) {
    if (_oauthBrowserOpen && state.event == AuthChangeEvent.signedIn) {
      unawaited(_dismissOAuthBrowser());
    }
  }

  void _handleAuthError(Object _) {
    if (_oauthBrowserOpen) unawaited(_dismissOAuthBrowser());
  }

  Future<void> _dismissOAuthBrowser() async {
    await _stopWaitingForOAuthReturn();
    try {
      await closeInAppWebView();
    } catch (_) {
      debugPrint('OAuth browser dismissal failed');
    }
  }

  Future<void> _stopWaitingForOAuthReturn() async {
    _oauthBrowserOpen = false;
    await _oauthReturnSubscription?.cancel();
    _oauthReturnSubscription = null;
  }

  Future<AppleAuthenticationResult> signInWithApple() async {
    final nativeResult = await _appleSignInDataSource.authenticate();
    return switch (nativeResult) {
      AppleNativeAuthenticated(
        :final userId,
        :final givenName,
        :final familyName,
      ) =>
        _persistAppleName(
          userId: userId,
          givenName: givenName,
          familyName: familyName,
        ),
      AppleNativeCancelled() => const AppleAuthenticationCancelled(),
      AppleNativeAuthenticationFailed(:final code) => AppleAuthenticationFailed(
        code,
      ),
    };
  }

  Future<AppleAuthenticationResult> _persistAppleName({
    required String userId,
    required String? givenName,
    required String? familyName,
  }) async {
    AppleProfileNameWriteOutcome profileNameOutcome;
    try {
      profileNameOutcome = await _appleProfileNameWriter.writeNameIfMissing(
        userId: userId,
        givenName: givenName,
        familyName: familyName,
      );
    } catch (_) {
      profileNameOutcome = AppleProfileNameWriteOutcome.warningWriteFailed;
    }
    return AppleAuthenticated(
      userId: userId,
      profileNameOutcome: profileNameOutcome,
    );
  }

  // 로그아웃
  Future<Result<bool, Exception>> signOut() async {
    final session = currentSession;
    final user = session?.user.id;
    try {
      if (user != null) {
        await _push?.beforeSignOut(user);
        if (!identical(currentSession, session)) {
          return Result.failure(Exception('계정이 변경되었습니다.'));
        }
      }
      await _client.auth.signOut();
      return const Result.success(true);
    } catch (_) {
      if (currentSession == null) _localLogout.add(null);
      return Result.failure(Exception('로그아웃에 실패했습니다.'));
    } finally {
      // The SDK clears the local session before the remote call can fail.
      if (currentUser == null) {
        try {
          await _onSignedOut?.call();
        } catch (_) {
          debugPrint('Post-logout cleanup failed');
        }
      }
      if (user != null) _push?.signOutFinished();
    }
  }
}
