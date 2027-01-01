import 'package:firebase_messaging/firebase_messaging.dart';

/// One notification as it reached this phone.
class PushNotice {
  const PushNotice({
    required this.id,
    required this.recipient,
    required this.body,
    required this.url,
  });

  factory PushNotice.received(RemoteMessage message) {
    final url = message.data['url'];
    return PushNotice(
      id: message.data['notificationId'] as String?,
      recipient: message.data['recipientId'] as String?,
      body: message.notification?.body ?? '',
      url: url is String && _tripUrl.hasMatch(url) ? url : '/notifications',
    );
  }

  static final _tripUrl = RegExp(r'^/trips/[0-9a-f-]{36}(\?tab=expenses)?$');

  /// Its row in the list, or null for a push that has none.
  final String? id;

  /// The account it was sent to, which may have left this phone meanwhile.
  final String? recipient;
  final String body;
  final String url;
}

abstract interface class PushInbox {
  /// The one whose press started the app. Only the first call answers.
  Future<PushNotice?> launch();
  Stream<PushNotice> get pressed;

  /// Arrives while the app is open. The system shows nothing then.
  Stream<PushNotice> get arrived;
}

class FirebasePushInbox implements PushInbox {
  @override
  Future<PushNotice?> launch() async {
    final message = await FirebaseMessaging.instance.getInitialMessage();
    return message == null ? null : PushNotice.received(message);
  }

  @override
  Stream<PushNotice> get pressed =>
      FirebaseMessaging.onMessageOpenedApp.map(PushNotice.received);

  @override
  Stream<PushNotice> get arrived =>
      FirebaseMessaging.onMessage.map(PushNotice.received);
}
