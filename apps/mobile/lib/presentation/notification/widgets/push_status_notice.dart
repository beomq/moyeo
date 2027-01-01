import 'package:flutter/material.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';

/// Why this phone gets no notifications, with the one press that helps.
class PushStatusNotice extends StatelessWidget {
  const PushStatusNotice({super.key, required this.push});

  final PushNotificationHelper push;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: push.status,
    builder: (context, status, _) {
      final (text, onPressed) = switch (status) {
        PushStatus.idle || PushStatus.active => (null, null),
        PushStatus.notAsked => ('이 휴대폰으로 알림 받기', push.ask),
        PushStatus.refused => (
          '휴대폰 설정에서 모여행 알림이 꺼져 있어요. 설정 열기',
          push.openSettings,
        ),
        PushStatus.unavailable => (
          '이 휴대폰으로 알림을 받을 수 없어요. 다시 확인',
          push.registerOnLogin,
        ),
        PushStatus.releaseUnconfirmed => (
          '이전 알림이 꺼졌는지 확인하지 못했어요. 다시 확인',
          push.registerOnLogin,
        ),
      };
      return text == null
          ? const SizedBox.shrink()
          : TextButton(
            onPressed: onPressed,
            child: Text(text, textAlign: TextAlign.center),
          );
    },
  );
}
