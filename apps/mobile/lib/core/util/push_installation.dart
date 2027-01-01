import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

enum PushPermission { canAsk, granted, refused }

abstract interface class PushDevice {
  Stream<String> get changes;
  Future<PushPermission> permission();

  /// Shows the system's own question. It can be asked once; after a refusal
  /// only [openSettings] leads back.
  Future<PushPermission> ask();
  Future<void> openSettings();
  Future<bool> ready();
  Future<String?> token();
  Future<void> discard();
}

class FirebasePushDevice implements PushDevice {
  FirebaseMessaging get _sdk => FirebaseMessaging.instance;

  @override
  Stream<String> get changes => _sdk.onTokenRefresh;

  static const _settings = MethodChannel('com.beomseok.moyeo/notifications');

  PushPermission _permission(NotificationSettings settings) =>
      switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => PushPermission.granted,
        AuthorizationStatus.notDetermined => PushPermission.canAsk,
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently => PushPermission.refused,
      };

  @override
  Future<PushPermission> permission() async =>
      _permission(await _sdk.getNotificationSettings());

  @override
  Future<PushPermission> ask() async =>
      _permission(await _sdk.requestPermission());

  @override
  Future<void> openSettings() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _settings.invokeMethod<void>('open');
    } else {
      await launchUrl(Uri.parse('app-settings:'));
    }
  }

  @override
  Future<bool> ready() async {
    // The open app tells it in its own words. The phone keeps the last choice,
    // and earlier versions chose the system banner.
    await _sdk.setForegroundNotificationPresentationOptions();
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
    if (current != user) throw StateError('세션이 변경됐어요.');
    await _client.from('push_subscriptions').delete()
        .eq('user_id', user).eq('endpoint', endpoint)
        .eq('auth', 'fcm').eq('p256dh', 'fcm');
    if (current != user) throw StateError('해제 여부를 확인할 수 없어요.');
  }
}
