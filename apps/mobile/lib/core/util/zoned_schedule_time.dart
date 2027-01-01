import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as tz;

/// Converts schedule wall times using the IANA rules for their actual date.
abstract final class ZonedScheduleTime {
  /// 현지 벽시계 값은 기기 시간대로 변환하지 않고 분까지만 보여 준다.
  static String? minutes(String? value) {
    if (value == null) return null;
    final match = RegExp(
      r'^((?:[01]\d|2[0-3]):[0-5]\d):[0-5]\d(?:\.\d{1,6})?$',
    ).firstMatch(value);
    return match?.group(1) ?? value;
  }

  static bool _initialized = false;

  static DateTime atLocation(DateTime instant, String timezone) =>
      tz.TZDateTime.from(instant, _location(timezone));

  /// Returns the UTC instant matching [localDate], [localTime], and [timezone].
  ///
  /// An unknown date and an all-day date intentionally return `null`. Invalid
  /// shapes, calendar values, IANA names, and nonexistent DST wall times throw
  /// [FormatException].
  static String? toUtcIso8601({
    required String? localDate,
    required String? localTime,
    required String? timezone,
  }) {
    if (localDate == null) {
      if (localTime != null) {
        throw const FormatException(
          'an unknown schedule date cannot have a time',
        );
      }
      if (timezone != null) _location(timezone);
      return null;
    }
    if (timezone == null) {
      throw const FormatException('a local schedule date requires a timezone');
    }

    final date = _parseDate(localDate);
    final location = _location(timezone);
    if (localTime == null) return null;
    final time = _parseTime(localTime);
    final local = tz.TZDateTime(
      location,
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
      time.second,
      time.millisecond,
      time.microsecond,
    );

    if (local.year != date.year ||
        local.month != date.month ||
        local.day != date.day ||
        local.hour != time.hour ||
        local.minute != time.minute ||
        local.second != time.second ||
        local.millisecond != time.millisecond ||
        local.microsecond != time.microsecond) {
      throw FormatException(
        '$localDate $localTime does not exist in $timezone',
      );
    }
    return local.toUtc().toIso8601String();
  }

  static DateTime _parseDate(String value) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) throw FormatException('invalid local date: $value');
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime.utc(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      throw FormatException('invalid local date: $value');
    }
    return date;
  }

  static _WallTime _parseTime(String value) {
    final match = RegExp(
      r'^(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,6}))?)?$',
    ).firstMatch(value);
    if (match == null) throw FormatException('invalid local time: $value');
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    final second = int.parse(match.group(3) ?? '0');
    if (hour > 23 || minute > 59 || second > 59) {
      throw FormatException('invalid local time: $value');
    }
    final fraction = (match.group(4) ?? '').padRight(6, '0');
    final micros = fraction.isEmpty ? 0 : int.parse(fraction);
    return _WallTime(
      hour,
      minute,
      second,
      micros ~/ Duration.microsecondsPerMillisecond,
      micros % Duration.microsecondsPerMillisecond,
    );
  }

  static tz.Location _location(String name) {
    if (!_initialized) {
      timezone_data.initializeTimeZones();
      _initialized = true;
    }
    try {
      return tz.getLocation(name);
    } on Object {
      throw FormatException('unknown IANA timezone: $name');
    }
  }
}

final class _WallTime {
  const _WallTime(
    this.hour,
    this.minute,
    this.second,
    this.millisecond,
    this.microsecond,
  );

  final int hour;
  final int minute;
  final int second;
  final int millisecond;
  final int microsecond;
}
