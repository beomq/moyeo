import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PushNotificationHelper {
  static final _messaging = FirebaseMessaging.instance;
  static final _supabase = Supabase.instance.client;

  // 알림 초기화 및 권한 허용 요청
  static Future<void> initialize() async {
    try {
      // 1. Firebase messaging 권한 요청
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      if (kDebugMode) {
        print('User granted notification permission: ${settings.authorizationStatus}');
      }

      // 2. iOS 포그라운드 알림 프리젠테이션 옵션 세팅
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      // 3. 토큰 갱신 시 자동 리스너 등록
      _messaging.onTokenRefresh.listen((token) {
        _registerTokenToSupabase(token);
      });

      // 4. 앱 구동 시 초기 토큰 등록 시도 (iOS는 APNS 토큰이 유효할 때만 실행)
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final apnsToken = await _messaging.getAPNSToken();
        if (apnsToken == null) {
          if (kDebugMode) {
            print('APNS token not available. Skipping FCM token retrieval.');
          }
          return;
        }
      }

      final token = await _messaging.getToken();
      if (token != null) {
        await _registerTokenToSupabase(token);
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error initializing push notification helper: $e');
      }
    }
  }

  // Supabase push_subscriptions 테이블에 토큰 upsert 등록
  static Future<void> _registerTokenToSupabase(String token) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        return;
      }

      await _supabase.from('push_subscriptions').upsert(
        {
          'user_id': userId,
          'endpoint': token,
          'p256dh': 'fcm',
          'auth': 'fcm',
        },
        onConflict: 'endpoint',
      );

      if (kDebugMode) {
        print('FCM token successfully registered to Supabase.');
      }
    } catch (e) {
      if (kDebugMode) {
        print('Failed to register FCM token to Supabase: $e');
      }
    }
  }

  // 로그인 성공 시 호출하여 토큰을 강제로 등록
  static Future<void> registerOnLogin() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final apnsToken = await _messaging.getAPNSToken();
        if (apnsToken == null) {
          if (kDebugMode) {
            print('APNS token not available. Skipping FCM token retrieval.');
          }
          return;
        }
      }

      final token = await _messaging.getToken();
      if (token != null) {
        await _registerTokenToSupabase(token);
      }
    } catch (e) {
      if (kDebugMode) {
        print('Failed to obtain token on login: $e');
      }
    }
  }
}
