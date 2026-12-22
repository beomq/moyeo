import 'package:moyeo/core/util/push_notification_helper.dart';

abstract interface class PostLoginRegistrar {
  Future<void> register();
}

class PushNotificationPostLoginRegistrar implements PostLoginRegistrar {
  const PushNotificationPostLoginRegistrar(this._push);
  final PushNotificationHelper _push;

  @override
  Future<void> register() => _push.registerOnLogin();
}
