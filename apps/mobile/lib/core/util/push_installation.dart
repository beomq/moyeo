import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class PushDevice {
  Stream<String> get changes;
  Future<bool> ready();
  Future<String?> token();
  Future<void> discard();
}

class FirebasePushDevice implements PushDevice {
  FirebaseMessaging get _sdk => FirebaseMessaging.instance;

  @override
  Stream<String> get changes => _sdk.onTokenRefresh;

  @override
  Future<bool> ready() async {
    final settings = await _sdk.requestPermission();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    await _sdk.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    return defaultTargetPlatform != TargetPlatform.iOS ||
        await _sdk.getAPNSToken() != null;
  }

  @override
  Future<String?> token() => _sdk.getToken();

  @override
  Future<void> discard() => _sdk.deleteToken();
}

class PushSubscriptions {
  PushSubscriptions(this._client);
  final SupabaseClient _client;

  String? get current => _client.auth.currentUser?.id;

  // Never update the owner. A unique collision is idempotent only if RLS
  // lets us see this same viewer's FCM registration.
  Future<bool> claim(String user, String endpoint) async {
    try {
      await _client.from('push_subscriptions').insert({
        'user_id': user,
        'endpoint': endpoint,
        'auth': 'fcm',
        'p256dh': 'fcm',
      });
      return true;
    } on PostgrestException catch (error) {
      if (error.code != '23505') rethrow;
      final own = await _client.from('push_subscriptions').select('id')
          .eq('user_id', user).eq('endpoint', endpoint)
          .eq('auth', 'fcm').eq('p256dh', 'fcm').maybeSingle();
      return own != null;
    }
  }

  Future<void> release(String user, String endpoint) async {
    if (current != user) throw StateError('세션이 변경되었습니다.');
    await _client.from('push_subscriptions').delete()
        .eq('user_id', user).eq('endpoint', endpoint)
        .eq('auth', 'fcm').eq('p256dh', 'fcm');
    if (current != user) throw StateError('해제 여부를 확인할 수 없습니다.');
  }
}
