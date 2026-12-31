import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/widgets/main_trip_card.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';

import '../../../tool/profile_support/fixture.dart';
import '../dashboard/home_phase_fixture.dart';

/// 다른 기기에서 나갔거나 여행장이 내보낸 뒤처럼, 모든 조회가 빈 답을 준다.
class _Server extends HomeServer {
  bool removed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final mine = request.url.queryParameters['select'] == 'trip_id';
    if (!removed && !mine) return super.send(request);
    final rows = [
      if (!removed) {'trip_id': profileTrip},
    ];
    return Future.value(
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(rows))),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
        request: request,
      ),
    );
  }
}

class _Stats extends MyPageStatsNotifier {
  @override
  MyPageStats build() => const MyPageStats();
}

void main() {
  testWidgets('목록에 남아 있던 나간 여행을 누르면 볼 수 없다고 알리고, 돌아와 새로 고치면 사라진다', (
    tester,
  ) async {
    final server = (await tester.runAsync(() async => _Server()))!;
    addTearDown(server.dispose);
    final router = GoRouter(
      initialLocation: '/trips',
      routes: [
        GoRoute(
          path: '/trips',
          builder: (_, _) => const TripListScreen(),
          routes: [
            GoRoute(
              path: ':tripId',
              builder:
                  (_, state) => TripWorkspaceScreen(
                    tripId: state.pathParameters['tripId']!,
                  ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await http.runWithClient(() async {
      await openHome(
        tester,
        server,
        size: const Size(402, 874),
        home: Router.withConfig(config: router),
        overrides: [
          notificationUnreadCountProvider.overrideWithValue(0),
          myPageStatsProvider.overrideWith(_Stats.new),
          tripListClockProvider.overrideWithValue(() => server.now),
        ],
      );
      server.removed = true;
      await tester.tap(find.byType(MainTripCard));
      await tester.pumpAndSettle();
      expect(find.text('존재하지 않는 여행이거나 접근 권한이 없습니다.'), findsOneWidget);
      expect(find.text('도쿄와 요코하마 겨울 여행'), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.fling(find.byType(MainTripCard), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(find.byType(MainTripCard), findsNothing);
      expect(find.text('아직 여행이 없어요'), findsOneWidget);
    }, () => server);
  });
}
