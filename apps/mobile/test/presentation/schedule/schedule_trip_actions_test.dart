import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart';

import '../../ui/touch_size_fixture.dart';
import '../dashboard/home_phase_fixture.dart';
import '../global_trip/fake_global_trip_gateway.dart';

void main() {
  touchTest(
    '일정에서 여행 관리 한 곳만 보이고 창도 한 번만 열린다',
    (tester, app) async {
      await app.open(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
        ],
      );
      await app.tab('일정');
      expect(find.text('여행 관리'), findsOneWidget);
      expect(find.text('일정 설정'), findsNothing);
      await tester.tap(find.byTooltip('여행 관리'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Dialog, '여행 제목 *'), findsOneWidget);
      await app.back();
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
    },
    sizes: const [duo],
    scales: const [1.0],
  );

  testWidgets('종료 여행의 한 줄 안내는 같은 여행의 지도 기록을 연다', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (_, _) => const Scaffold(
                body: ScheduleTripActions(tripId: 'trip-1', hasEnded: true),
              ),
        ),
        GoRoute(
          path: '/trips/:tripId/visits/import',
          builder: (_, state) => Text('기록: ${state.pathParameters['tripId']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scheduleSetupControllerProvider.overrideWith(_IncompleteSetup.new),
        ],
        child: MaterialApp.router(theme: lightTheme, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('여행 날짜 설정'), findsNothing);
    await tester.tap(find.text('내 여행 지도에 기록'));
    await tester.pumpAndSettle();
    expect(find.text('기록: trip-1'), findsOneWidget);
  });

  testWidgets('incomplete setup links to management without separate routes', (
    tester,
  ) async {
    var managementOpenCount = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scheduleSetupControllerProvider.overrideWith(_IncompleteSetup.new),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: ScheduleTripActions(
              tripId: 'trip-1',
              hasEnded: false,
              onManageTrip: () => managementOpenCount += 1,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('schedule-trip-management-prompt')),
      findsOneWidget,
    );
    expect(find.text('여행 날짜 설정'), findsOneWidget);
    expect(find.textContaining('내 참여 날짜'), findsNothing);
    expect(find.byKey(const Key('schedule-route-editor')), findsNothing);
    expect(find.byKey(const Key('schedule-personal-itinerary')), findsNothing);

    await tester.tap(find.byKey(const Key('schedule-trip-management-prompt')));
    expect(managementOpenCount, 1);
  });
}

class _IncompleteSetup extends ScheduleSetupController {
  @override
  ScheduleSetupState build(String tripId) => const ScheduleSetupState(
    cityPeriodComplete: false,
    personalComplete: false,
  );
}
