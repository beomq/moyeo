import 'package:flutter/services.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/util/trip_period.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:share_plus/share_plus.dart';

/// 초대를 내보낸 결과. [closed]는 공유 창을 보내지 않고 닫은 것이다.
enum InviteSend { sent, closed, failed }

/// 여행 이름과 날짜, 초대 링크를 휴대폰의 공유 창에 넘긴다.
Future<InviteSend> shareTripInvite(
  Trip trip,
  String token, {
  required Rect? origin,
}) async {
  try {
    final result = await Share.share(
      '${trip.title}\n${TripPeriod(trip.startDate, trip.endDate).label()}\n같이 가요!\n${Config.tripInviteDeepLink(token)}',
      // 아이패드는 창이 나올 자리를 알아야 한다.
      sharePositionOrigin: origin,
    );
    return result.status == ShareResultStatus.dismissed
        ? InviteSend.closed
        : InviteSend.sent;
  } on PlatformException {
    return InviteSend.failed;
  }
}

Future<InviteSend> copyTripInvite(String token) async {
  try {
    await Clipboard.setData(
      ClipboardData(text: Config.tripInviteDeepLink(token)),
    );
    return InviteSend.sent;
  } on PlatformException {
    return InviteSend.failed;
  }
}
