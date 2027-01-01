import 'package:moyeo/core/util/trip_timing.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart'
    show scheduleDateKey, scheduleTimeLabel;

/// 하루에 다녀온 곳과 그날의 사진.
typedef TripDay =
    ({
      int number,
      DateTime date,
      List<({ScheduleItem stop, List<Photo> photos})> stops,
      List<Photo> others,
    });

/// 여행을 하루씩 나눈다. 사진은 이어 둔 일정의 날에, 이어 둔 일정이 없으면 찍은
/// 날에 둔다. 여행 날짜에 들지 않는 사진은 `undated`로 남겨 빠뜨리지 않는다.
///
/// 찍은 시각은 사진에 적힌 현지 시각이 시간대 없이 저장된다. 그래서 글자의 날짜가
/// 곧 그곳의 날짜이고, 시간대를 바꾸면 이른 아침 사진이 전날로 간다.
({List<TripDay> days, List<Photo> undated}) tripDays(TripWorkspace workspace) {
  final start = calendarDay(workspace.trip.startDate);
  final end = calendarDay(workspace.trip.endDate);
  if (start == null || end == null || end.isBefore(start)) {
    return (days: const [], undated: workspace.photos);
  }
  final stops = {
    for (final s in workspace.schedules)
      if (s.status == 'confirmed') s.id: s,
  };
  final first = workspace.trip.startDate.substring(0, 10);
  final last = workspace.trip.endDate.substring(0, 10);
  // 날짜가 없거나 여행 밖인 일정에 이어 둔 사진은 찍은 날을 따른다.
  final placed = {
    for (final s in stops.values)
      if (scheduleDateKey(s) case final day
          when day.compareTo(first) >= 0 && day.compareTo(last) <= 0)
        s.id,
  };
  final left = [...workspace.photos];
  List<Photo> take(bool Function(Photo) test) {
    final taken =
        left.where(test).toList()
          ..sort((a, b) => (a.takenAt ?? '').compareTo(b.takenAt ?? ''));
    left.removeWhere(test);
    return taken;
  }

  final days = <TripDay>[];
  for (var i = 0; i <= end.difference(start).inDays; i++) {
    final date = start.add(Duration(days: i));
    final key = date.toIso8601String().substring(0, 10);
    final today =
        stops.values.where((s) => scheduleDateKey(s) == key).toList()
          // 시각이 없으면 '종일' 같은 말이라 숫자 뒤에 온다.
          ..sort(
            (a, b) => scheduleTimeLabel(a).compareTo(scheduleTimeLabel(b)),
          );
    days.add((
      number: i + 1,
      date: date,
      stops: [
        for (final stop in today)
          (stop: stop, photos: take((p) => p.scheduleId == stop.id)),
      ],
      others: take(
        (p) =>
            !placed.contains(p.scheduleId) &&
            p.takenAt?.startsWith(key) == true,
      ),
    ));
  }
  return (days: days, undated: left);
}
