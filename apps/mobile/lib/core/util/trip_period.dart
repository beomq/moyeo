import 'package:moyeo/core/util/trip_timing.dart';

/// Calendar days are UTC midnights so daylight saving cannot change the count.
final class TripPeriod {
  TripPeriod(String from, String to) : start = _day(from), end = _day(to) {
    if (end.isBefore(start)) throw const FormatException('Invalid trip period');
  }

  final DateTime start;
  final DateTime end;

  static DateTime _day(String value) {
    final day = calendarDay(value);
    if (value.length != 10 || day == null) {
      throw const FormatException('Invalid trip date');
    }
    return day;
  }

  int get days => end.difference(start).inDays + 1;

  String label({bool year = true, bool duration = false}) {
    String full(DateTime d, bool withYear) =>
        '${withYear ? '${d.year}년 ' : ''}${d.month}월 ${d.day}일';
    if (start == end) return full(start, year);
    final range =
        start.year == end.year && start.month == end.month
            ? '${year ? '${start.year}년 ' : ''}${start.month}월 ${start.day}~${end.day}일'
            : '${full(start, year)}~${full(end, year && start.year != end.year)}';
    return duration ? '$range · $days일' : range;
  }
}
