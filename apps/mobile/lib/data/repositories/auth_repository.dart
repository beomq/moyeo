import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:moyeo/core/util/result.dart';

class AuthRepository {
  final SupabaseClient _client = Supabase.instance.client;

  // 현재 사용자 세션 가져오기
  Session? get currentSession => _client.auth.currentSession;

  // 현재 로그인한 사용자 정보
  User? get currentUser => _client.auth.currentUser;

  // 로그인 상태 스트림 감지
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  // 1. Google OAuth Login
  Future<Result<bool, Exception>> signInWithGoogle() async {
    try {
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'io.moyeo://login-callback',
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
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
        await _client.auth.signInWithOAuth(
          OAuthProvider.kakao,
          redirectTo: 'io.moyeo://login-callback',
          authScreenLaunchMode: LaunchMode.externalApplication,
        );
        return const Result.success(true);
      } on AuthException catch (ae) {
        return Result.failure(Exception('카카오 로그인 실패: ${ae.message}'));
      } catch (err) {
        return Result.failure(Exception('카카오 로그인 오류: $err'));
      }
    }
  }

  // 로그아웃
  Future<Result<bool, Exception>> signOut() async {
    try {
      await _client.auth.signOut();
      return const Result.success(true);
    } on AuthException catch (e) {
      return Result.failure(Exception('로그아웃 실패: ${e.message}'));
    } catch (e) {
      return Result.failure(Exception('로그아웃 중 오류 발생: $e'));
    }
  }
}
