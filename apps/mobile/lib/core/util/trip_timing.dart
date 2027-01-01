/// 여행의 시기. 시작일이나 종료일을 읽을 수 없으면 지어내지 않고 [unknown]이다.
enum TripPhase { before, during, after, unknown }

/// 여행 날짜와 오늘로 정한 시기. 머리글 배지와 홈, 지도 기록이 모두 이 값을
/// 받으므로 서로 다른 시기를 말할 수 없다.
final class TripTiming {
  const TripTiming._(this.now, this.phase, this.daysUntilStart);

  /// [there]는 여행하는 곳의 오늘이고, 모르면 휴대폰의 오늘이다. 떠나는 날은 집의
  /// 아침에 시작하므로 둘 가운데 먼저 온 날짜로 시작하고, 끝나는 날은 그곳의
  /// 날짜로 본다.
  factory TripTiming.of({
    required String startDate,
    required String endDate,
    required DateTime now,
    DateTime? there,
  }) {
    final start = calendarDay(startDate);
    final end = calendarDay(endDate);
    if (start == null || end == null) {
      return TripTiming._(now, TripPhase.unknown, 0);
    }
    // 시각과 서머타임이 일수에 섞이지 않도록 달력 날짜만 UTC 자정으로 센다.
    final here = DateTime.utc(now.year, now.month, now.day);
    final place = there ?? here;
    final today = here.isAfter(place) ? here : place;
    if (today.isBefore(start)) {
      return TripTiming._(
        now,
        TripPhase.before,
        start.difference(today).inDays,
      );
    }
    return TripTiming._(
      now,
      place.isAfter(end) ? TripPhase.after : TripPhase.during,
      0,
    );
  }

  final DateTime now;
  final TripPhase phase;

  /// 출발까지 남은 달력 일수. 여행 전이 아니면 0이다.
  final int daysUntilStart;
}

/// `YYYY-MM-DD`로 시작하는 실제 달력 날짜만 읽는다. `DateTime.tryParse`는
/// 2026-02-30을 3월 2일로 넘겨 읽으므로 원문과 다시 맞춰 본다.
DateTime? calendarDay(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  final day = DateTime.utc(parsed.year, parsed.month, parsed.day);
  return value.startsWith(day.toIso8601String().substring(0, 10)) ? day : null;
}
