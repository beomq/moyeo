import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/datasources/apple_profile_name_writer.dart';
import 'package:moyeo/data/datasources/apple_sign_in_data_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart' show closeInAppWebView;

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
    AppleSignInDataSource? appleSignInDataSource,
    AppleProfileNameWriter? appleProfileNameWriter,
    Future<void> Function()? onSignedOut,
  }) : this._(
         client ?? Supabase.instance.client,
         appleSignInDataSource,
         appleProfileNameWriter,
         onSignedOut,
       );

  AuthRepository._(
    SupabaseClient client,
    AppleSignInDataSource? appleSignInDataSource,
    AppleProfileNameWriter? appleProfileNameWriter,
    Future<void> Function()? onSignedOut,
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
      _onSignedOut = onSignedOut;

  final AppleProfileNameWriter _appleProfileNameWriter;
  final AppleSignInDataSource _appleSignInDataSource;
  final SupabaseClient _client;
  final Future<void> Function()? _onSignedOut;
  StreamSubscription<AuthState>? _oauthReturnSubscription;
  var _oauthBrowserOpen = false;

  // 현재 사용자 세션 가져오기
  Session? get currentSession => _client.auth.currentSession;

  // 현재 로그인한 사용자 정보
  User? get currentUser => _client.auth.currentUser;

  // 로그인 상태 스트림 감지
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  // 1. Google OAuth Login
  Future<Result<bool, Exception>> signInWithGoogle() async {
    try {
      await _launchOAuth(OAuthProvider.google);
      return const Result.success(true);
    } on AuthException catch (e) {
      return Result.failure(Exception('구글 로그인 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('구글 로그인 중 알 수 없는 오류 발생: $e'));
    }
  }

  // 2. Kakao OAuth Login
  Future<Result<bool, Exception>> signInWithKakao() async {
    try {
      bool isInstalled = await kakao.isKakaoTalkInstalled();
      kakao.OAuthToken token;

      if (isInstalled) {
        token = await kakao.UserApi.instance.loginWithKakaoTalk();
      } else {
        token = await kakao.UserApi.instance.loginWithKakaoAccount();
      }

      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.kakao,
        idToken: token.idToken!,
        accessToken: token.accessToken,
      );
      return const Result.success(true);
    } catch (e) {
      // 네이티브 SDK 실패 시 웹 리다이렉트 시도
      try {
        await _launchOAuth(OAuthProvider.kakao);
        return const Result.success(true);
      } on AuthException catch (ae) {
        return Result.failure(Exception('카카오 로그인 실패: ${ae.message}'));
      } catch (err) {
        return Result.failure(Exception('카카오 로그인 오류: $err'));
      }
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
      if (!launched) await _stopWaitingForOAuthReturn();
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
    try {
      await _client.auth.signOut();
      try {
        await _onSignedOut?.call();
      } catch (_) {
        debugPrint('Post-logout cleanup failed');
      }
      return const Result.success(true);
    } on AuthException catch (e) {
      return Result.failure(Exception('로그아웃 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('로그아웃 중 오류 발생: $e'));
    }
  }
}
