import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/util/korean_schedule_time.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';

class TodayScheduleEntry {
  const TodayScheduleEntry({
    required this.schedule,
    required this.timeLabel,
    required this.dayNumber,
  });

  final ScheduleItem schedule;
  final String timeLabel;
  final int dayNumber;
}

List<TodayScheduleEntry> projectTodaySchedules(
  TripWorkspace workspace, {
  required DateTime now,
}) {
  final entries = <TodayScheduleEntry>[];
  for (final item in workspace.schedules) {
    if (item.status != 'confirmed') continue;
    final instant = inKoreanTime(item.startAt);
    final date = item.localStartDate ??
        (instant != null && instant.length >= 10
            ? instant.substring(0, 10)
            : null);
    if (date == null) continue;
    final zone = item.localStartDate == null ? legacyScheduleZone : item.timezone;
    final localNow = zone == null
        ? now
        : ZonedScheduleTime.atLocation(now, zone);
    if (date != _date(localNow)) continue;

    String time = '시간 미정';
    if (item.localStartDate != null) {
      final localTime = item.localStartTime;
      if (localTime != null) time = localTime.substring(0, 5);
    } else if (instant != null &&
        instant.length >= 16 &&
        DateTime.tryParse(instant) != null) {
      final legacyTime = instant.substring(11, 16);
      if (legacyTime != '00:00') time = legacyTime;
    }
    entries.add(TodayScheduleEntry(
      schedule: item,
      timeLabel: time,
      dayNumber: _calendarDay(date)
          .difference(_calendarDay(workspace.trip.startDate))
          .inDays + 1,
    ));
  }
  entries.sort((a, b) {
    final order = a.schedule.sortOrder.compareTo(b.schedule.sortOrder);
    return order != 0 ? order : a.schedule.id.compareTo(b.schedule.id);
  });
  return List.unmodifiable(entries);
}

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

// UTC here is only a calendar ordinal, never a synthesized schedule instant.
DateTime _calendarDay(String date) {
  final parsed = DateTime.parse(date);
  return DateTime.utc(parsed.year, parsed.month, parsed.day);
}
