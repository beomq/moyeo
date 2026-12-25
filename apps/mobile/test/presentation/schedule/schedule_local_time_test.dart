import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

void main() {
  test('canonical civil fields render without device timezone conversion', () {
    final schedule = _schedule(
      startAt: '2026-07-01T23:30:00Z',
      localStartDate: '2026-07-02',
      localStartTime: '08:30',
      timezone: 'Asia/Tokyo',
    );

    expect(scheduleDateKey(schedule), '2026-07-02');
    expect(scheduleTimeLabel(schedule), '08:30');
    expect(scheduleFullDateLabel(schedule), '2026.07.02 (목)');
  });

  test('null schedule instant stays explicitly undated and reachable', () {
    final schedule = _schedule(startAt: null);

    expect(scheduleDateKey(schedule, '2026-07-10'), undatedScheduleDateKey);
    expect(scheduleTimeLabel(schedule), '날짜 미정');
    expect(scheduleFullDateLabel(schedule), '날짜 미정');
    expect(scheduleIsUndated(schedule), isTrue);
  });

  test('canonical date without time is all-day, not midnight', () {
    final schedule = _schedule(
      startAt: null,
      localStartDate: '2026-07-02',
      localStartTime: null,
      timezone: 'Europe/Rome',
    );

    expect(scheduleTimeLabel(schedule), '종일');
    expect(scheduleIsAllDay(schedule), isTrue);
  });

  test('a legacy schedule keeps the day and time it was entered with', () {
    // Entered as 10:00, answered by the server in UTC.
    final schedule = _schedule(startAt: '2026-07-10T01:00:00+00:00');

    expect(scheduleDateKey(schedule), '2026-07-10');
    expect(scheduleTimeLabel(schedule), '10:00');
    expect(scheduleFullDateLabel(schedule), '2026.07.10 (금)');
  });

  test('legacy midnight remains a real wall time on its own day', () {
    final schedule = _schedule(startAt: '2026-07-09T15:00:00+00:00');

    expect(scheduleDateKey(schedule), '2026-07-10');
    expect(scheduleTimeLabel(schedule), '00:00');
  });

  testWidgets('default date selector keeps undated schedules reachable', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: ScheduleDateSelector(
            days: const [],
            selectedDate: 'wishlist',
            showUndated: true,
            onSelect: (value) => selected = value,
          ),
        ),
      ),
    );

    await tester.tap(find.text('날짜 미정'));

    expect(selected, undatedScheduleDateKey);
  });
}

ScheduleItem _schedule({
  required String? startAt,
  String? localStartDate,
  String? localStartTime,
  String? timezone,
}) => ScheduleItem(
  id: 'schedule',
  tripId: 'trip',
  title: '일정',
  description: '',
  startAt: startAt,
  endAt: startAt,
  sortOrder: 1,
  createdBy: 'user',
  status: 'confirmed',
  localStartDate: localStartDate,
  localStartTime: localStartTime,
  timezone: timezone,
);
