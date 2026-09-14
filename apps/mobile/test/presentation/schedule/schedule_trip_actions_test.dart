import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_header.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart';

void main() {
  test('visit-map recording is available only after the trip end date', () {
    final clock = DateTime(2026, 9, 12, 15);

    expect(tripHasEnded(endDate: '2026-09-11', now: clock), isTrue);
    expect(tripHasEnded(endDate: '2026-09-12', now: clock), isFalse);
    expect(tripHasEnded(endDate: '2026-09-13', now: clock), isFalse);
    expect(tripHasEnded(endDate: 'not-a-date', now: clock), isFalse);
  });

  testWidgets('schedule header exposes one trip-management entry', (
    tester,
  ) async {
    var managementOpenCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: ScheduleHeader(
            isViewer: false,
            onOpenReorder: () {},
            onManageTrip: () => managementOpenCount += 1,
          ),
        ),
      ),
    );

    expect(find.text('여행 관리'), findsOneWidget);
    expect(find.text('일정 설정'), findsNothing);
    await tester.tap(find.byKey(const Key('schedule-trip-management')));
    expect(managementOpenCount, 1);
  });

  testWidgets('incomplete setup links to management without separate routes', (
    tester,
  ) async {
    var managementOpenCount = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scheduleSetupControllerProvider.overrideWith(_IncompleteSetup.new),
          scheduleClockProvider.overrideWithValue(() => DateTime(2026, 9, 12)),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: ScheduleTripActions(
              tripId: 'trip-1',
              endDate: '2026-09-12',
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
    expect(find.textContaining('내 참여 날짜'), findsOneWidget);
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
