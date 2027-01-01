import 'package:moyeo/core/util/trip_timing.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';

/// 여행하는 곳의 시계. 일정에 적는 시각은 그곳에서 볼 시각이므로 오늘과 다음
/// 일정도 이 시계로 정한다. 집에 있는 사람의 휴대폰은 다른 날일 수 있다.
///
/// 시간대는 일정에 적힌 것, 그 일정의 도시, 그날 머무는 도시, 여행의 첫 도시
/// 순서로 찾는다. 아무 도시도 모르면 휴대폰의 시계다.
///
/// 떠나는 날은 집에서 시작한다. 도시를 적지 않은 첫날 일정은 휴대폰이 그곳에 닿을
/// 때까지 휴대폰의 시계로 읽는다. 아침의 공항 집합은 집의 시각이기 때문이다.
final class PlaceClock {
  PlaceClock(Iterable<TripStop> stops)
    : _stops = [
        for (final stop in [...stops]
          ..sort((a, b) => a.position.compareTo(b.position)))
          if (_known(stop.timezone ?? stop.destination?.timezone)
              case final zone?)
            (
              id: stop.id,
              zone: zone,
              from: calendarDay(stop.localStartDate ?? ''),
              to: calendarDay(stop.localEndDate ?? ''),
            ),
      ];

  static final phone = PlaceClock(const []);

  final List<({String id, String zone, DateTime? from, DateTime? to})> _stops;

  /// [item]이 있는 [day]의 시간대. `null`이면 휴대폰의 시계로 읽는다.
  String? zoneOf(
    ScheduleItem item,
    DateTime day,
    DateTime now, {
    DateTime? tripStart,
  }) {
    if (_known(item.timezone) case final zone?) return zone;
    final stop = item.stopId ?? item.departureStopId;
    for (final s in _stops) {
      if (s.id == stop) return s.zone;
    }
    final zone =
        _here([
          for (final s in _stops)
            if (s.from != null &&
                s.to != null &&
                !day.isBefore(s.from!) &&
                !day.isAfter(s.to!))
              s.zone,
        ], now) ??
        _stops.firstOrNull?.zone;
    return zone != null && day == tripStart && !_sameClock(zone, now, now)
        ? null
        : zone;
  }

  /// [day]의 [item]에 적힌 시각이 지금 휴대폰의 시계와 다르게 읽히는지.
  bool elsewhere(
    ScheduleItem item,
    DateTime day,
    DateTime now, {
    DateTime? tripStart,
  }) {
    final zone = zoneOf(item, day, now, tripStart: tripStart);
    return zone != null &&
        !_sameClock(zone, instantIn(zone, day, '12:00', now) ?? now, now);
  }

  /// [at]에 휴대폰과 [zone]의 시계가 같은지. 겨울에 여름 여행을 볼 때도 맞도록
  /// 휴대폰의 시간대도 그때의 것으로 본다.
  static bool _sameClock(String zone, DateTime at, DateTime now) =>
      ZonedScheduleTime.atLocation(at, zone).timeZoneOffset ==
      now.add(at.difference(now)).timeZoneOffset;

  /// 지금 여행하는 곳의 달력 날짜. 도시를 옮기는 날에는 두 곳이 모두 오늘이다.
  DateTime today(DateTime now) {
    final staying = <String>[];
    String? last;
    for (final s in _stops) {
      final day = dayIn(s.zone, now);
      if (s.from == null || day.isBefore(s.from!)) continue;
      last = s.zone;
      if (s.to != null && !day.isAfter(s.to!)) staying.add(s.zone);
    }
    return dayIn(_here(staying, now) ?? last ?? _stops.firstOrNull?.zone, now);
  }

  /// 다음에 그곳의 날짜가 바뀌는 순간.
  DateTime? nextMidnight(DateTime now) {
    DateTime? next;
    for (final zone in {for (final s in _stops) s.zone}) {
      final day = dayIn(zone, now).add(const Duration(days: 1));
      final at = instantIn(zone, day, '00:00', now);
      if (at != null && (next == null || at.isBefore(next))) next = at;
    }
    return next;
  }

  /// 도시를 옮기는 날의 두 곳 가운데 휴대폰이 있는 곳. 집에 있는 사람이면 먼저
  /// 떠나는 곳이다.
  static String? _here(List<String> zones, DateTime now) =>
      zones.where((zone) => _sameClock(zone, now, now)).firstOrNull ??
      zones.firstOrNull;

  static String? _known(String? zone) {
    if (zone == null) return null;
    try {
      ZonedScheduleTime.atLocation(DateTime.utc(2000), zone);
      return zone;
    } on FormatException {
      return null;
    }
  }
}

/// [zone]에서 [now]의 달력 날짜. `null`이면 휴대폰의 날짜다.
DateTime dayIn(String? zone, DateTime now) {
  final local = zone == null ? now : ZonedScheduleTime.atLocation(now, zone);
  return DateTime.utc(local.year, local.month, local.day);
}

/// [zone]의 시계가 [day] [time]을 가리키는 순간. 시계를 앞당기며 건너뛴 시각은
/// 한 시간 뒤로 읽는다. [zone]이 `null`이면 [now]를 가리키는 휴대폰의 시계다. 없는 순간이라고 하면 그 일정이 온종일 다음 일정으로 남는다.
DateTime? instantIn(String? zone, DateTime day, String time, DateTime now) {
  final date = day.toIso8601String().substring(0, 10);
  if (zone == null) {
    final wall = DateTime.tryParse('${date}T${time}Z');
    if (wall == null) return null;
    final near = wall.subtract(now.timeZoneOffset);
    return wall.subtract(now.add(near.difference(now)).timeZoneOffset);
  }
  final hour = int.tryParse(time.split(':').first);
  if (hour == null) return null;
  for (final shown in [hour, hour + 1]) {
    try {
      return DateTime.parse(
        ZonedScheduleTime.toUtcIso8601(
          localDate: date,
          localTime: '$shown'.padLeft(2, '0') + time.substring(2),
          timezone: zone,
        )!,
      );
    } on FormatException {
      continue;
    }
  }
  return null;
}
