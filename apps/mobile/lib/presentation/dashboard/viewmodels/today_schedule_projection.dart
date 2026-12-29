import 'package:moyeo/core/util/trip_timing.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/util/korean_schedule_time.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';

class TodayScheduleEntry {
  const TodayScheduleEntry({
    required this.schedule,
    required this.timeLabel,
    required this.dayNumber,
    required this.startsAt,
  });

  final ScheduleItem schedule;
  final String timeLabel;

  /// 여행 며칠째인지. 여행 시작일을 읽을 수 없으면 `null`이다.
  final int? dayNumber;

  /// 일정에 적힌 시간대에서 시작하는 순간. 시각이 없으면 `null`이다.
  final DateTime? startsAt;

  /// 아직 시작하지 않았는지. 시각이 없는 일정은 지났다고 할 수 없다.
  bool isAhead(DateTime now) => startsAt?.isAfter(now) ?? true;
}

List<TodayScheduleEntry> projectTodaySchedules(
  TripWorkspace workspace, {
  required DateTime now,
}) {
  final tripStart = calendarDay(workspace.trip.startDate);
  final entries = <TodayScheduleEntry>[];
  for (final item in workspace.schedules) {
    final slot = _slotOf(item, now);
    if (slot == null || slot.day != slot.today) continue;
    entries.add(TodayScheduleEntry(
      schedule: item,
      timeLabel: slot.time?.substring(0, 5) ?? '시간 미정',
      dayNumber: tripStart == null
          ? null
          : slot.day.difference(tripStart).inDays + 1,
      startsAt: slot.time == null ? null : _instant(slot, slot.day, slot.time!),
    ));
  }
  entries.sort((a, b) {
    final order = a.schedule.sortOrder.compareTo(b.schedule.sortOrder);
    return order != 0 ? order : a.schedule.id.compareTo(b.schedule.id);
  });
  return List.unmodifiable(entries);
}

/// 먼저 시작하는 것부터. 시각이 없는 일정은 그 뒤에 두고, 시작이 같거나 시각이
/// 없는 일정끼리는 [entries]의 순서를 지킨다.
List<TodayScheduleEntry> inStartOrder(List<TodayScheduleEntry> entries) {
  final ordered = entries.indexed.toList();
  ordered.sort((a, b) {
    final (aIndex, TodayScheduleEntry(startsAt: aStart)) = a;
    final (bIndex, TodayScheduleEntry(startsAt: bStart)) = b;
    if (aStart != null && bStart != null) {
      final byStart = aStart.compareTo(bStart);
      if (byStart != 0) return byStart;
    } else if (aStart != null || bStart != null) {
      return aStart != null ? -1 : 1;
    }
    return aIndex.compareTo(bIndex);
  });
  return [for (final (_, entry) in ordered) entry];
}

/// 오늘 일정이 다음으로 달라지는 순간: 일정이 시작하거나, 일정에 적힌 시간대에서
/// 그 날이 시작하거나 끝날 때다.
DateTime? nextScheduleChange(TripWorkspace workspace, {required DateTime now}) {
  DateTime? next;
  for (final item in workspace.schedules) {
    final slot = _slotOf(item, now);
    if (slot == null) continue;
    for (final moment in [
      _instant(slot, slot.day, '00:00'),
      if (slot.time case final time?) _instant(slot, slot.day, time),
      _instant(slot, slot.day.add(const Duration(days: 1)), '00:00'),
    ]) {
      if (moment == null || !moment.isAfter(now)) continue;
      if (next == null || moment.isBefore(next)) next = moment;
    }
  }
  return next;
}

/// 일정에 적힌 날짜와 시각(초가 있으면 초까지), 그것을 읽을 시간대와 그 시간대의
/// 오늘. 시간대가 없거나 모르는 이름이면 휴대폰 시계로 읽는다.
typedef _Slot = ({DateTime day, String? time, String? zone, DateTime today});

_Slot? _slotOf(ScheduleItem item, DateTime now) {
  if (item.status != 'confirmed') return null;
  final instant = inKoreanTime(item.startAt);
  final date =
      item.localStartDate ??
      (instant != null && instant.length >= 10
          ? instant.substring(0, 10)
          : null);
  final day = date == null ? null : calendarDay(date);
  if (day == null) return null;

  String? time;
  if (item.localStartDate != null) {
    time = item.localStartTime;
  } else if (instant!.length >= 16 && DateTime.tryParse(instant) != null) {
    final legacyTime = instant.substring(11).split('+').first;
    if (!legacyTime.startsWith('00:00')) time = legacyTime;
  }

  var zone = item.localStartDate == null ? legacyScheduleZone : item.timezone;
  var localNow = now;
  if (zone != null) {
    try {
      localNow = ZonedScheduleTime.atLocation(now, zone);
    } on FormatException {
      zone = null;
    }
  }
  return (
    day: day,
    time: time,
    zone: zone,
    today: DateTime.utc(localNow.year, localNow.month, localNow.day),
  );
}

/// [slot]의 시간대에서 [day] [time]인 순간. 시계를 앞당기며 건너뛴 시각에는 그런
/// 순간이 없다.
DateTime? _instant(_Slot slot, DateTime day, String time) {
  final date = day.toIso8601String().substring(0, 10);
  final zone = slot.zone;
  if (zone == null) return DateTime.tryParse('${date}T$time');
  try {
    return DateTime.parse(
      ZonedScheduleTime.toUtcIso8601(
        localDate: date,
        localTime: time,
        timezone: zone,
      )!,
    );
  } on FormatException {
    return null;
  }
}
