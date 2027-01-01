import 'dart:convert';

import 'package:moyeo/core/util/korean_schedule_time.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/trip_models.dart';

class ScheduleMeta {
  final String memo;
  final String category;
  final List<Map<String, dynamic>> links;

  const ScheduleMeta({
    required this.memo,
    this.category = '',
    required this.links,
  });
}

/// 표시용 메모는 표지 정보를 걷어내므로 저장할 때는 원문에서 바꾼 값만 덮어쓴다.
Map<String, dynamic> editableScheduleDescription(String description) {
  if (description.trimLeft().startsWith('{')) {
    try {
      final decoded = jsonDecode(description);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // 예전 일정에는 일반 텍스트가 들어 있다.
    }
  }
  return {'memo': description, 'links': []};
}

ScheduleMeta parseScheduleMeta(String description) {
  try {
    if (description.startsWith('{') && description.endsWith('}')) {
      final parsed = jsonDecode(description) as Map<String, dynamic>;
      final rawLinks = parsed['links'] as List<dynamic>? ?? [];
      return ScheduleMeta(
        memo: cleanScheduleMemo(parsed['memo'] as String? ?? ''),
        category: parsed['category'] as String? ?? '',
        links:
            rawLinks
                .whereType<Map>()
                .map((link) => Map<String, dynamic>.from(link))
                .toList(),
      );
    }
  } catch (_) {
    return ScheduleMeta(memo: cleanScheduleMemo(description), links: const []);
  }

  return ScheduleMeta(memo: cleanScheduleMemo(description), links: const []);
}

String cleanScheduleMemo(String memo) {
  var result = memo;
  if (result.startsWith('[coverImage:')) {
    final closingBracket = result.indexOf(']');
    if (closingBracket >= 0) {
      result = result.substring(closingBracket + 1).trimLeft();
    }
  }
  if (result.startsWith('wishlist_memo:')) {
    result = result.substring('wishlist_memo:'.length);
  }
  return result.trim();
}

List<DateTime> getTripDays(
  String startDate,
  String endDate, {
  int? limit = 366,
}) {
  // 기기에서 자정이 없거나 하루가 24시간이 아닌 날에도 여행 날짜를 그대로 센다.
  DateTime? calendarDay(String value) =>
      value.length < 10
          ? null
          : DateTime.tryParse('${value.substring(0, 10)}T00:00:00Z');

  final start = calendarDay(startDate);
  final end = calendarDay(endDate);
  if (start == null || end == null) return const [];

  final days = <DateTime>[];
  for (
    var cursor = start;
    !cursor.isAfter(end);
    cursor = cursor.add(const Duration(days: 1))
  ) {
    days.add(cursor);
    if (limit != null && days.length >= limit) break;
  }
  return days.isEmpty ? [start] : days;
}

String dateKey(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// 오늘이 선택 가능한 여행 날짜가 아니면 첫날을 쓴다.
String initialTripDateKey(List<DateTime> days, DateTime now) {
  final today = dateKey(now);
  return days.any((day) => dateKey(day) == today) ? today : dateKey(days.first);
}

String weekdayKo(DateTime date) {
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  return weekdays[date.weekday - 1];
}

const undatedScheduleDateKey = 'undated';
const outsideScheduleDateKey = 'outside';

bool scheduleOutsideTrip(ScheduleItem item, Trip trip) {
  if (item.status != 'confirmed') return false;
  final day = scheduleDateKey(item);
  return day != undatedScheduleDateKey &&
      (day.compareTo(trip.startDate) < 0 || day.compareTo(trip.endDate) > 0);
}

/// Returns the schedule's canonical civil date without converting it through
/// the device timezone. [fallbackDate] remains accepted for source
/// compatibility but is deliberately ignored: an undated item must never be
/// inferred to occur on the trip's first day.
String scheduleDateKey(ScheduleItem schedule, [String? fallbackDate]) {
  final localDate = _nonEmpty(schedule.localStartDate);
  if (localDate != null) return localDate;
  return _legacyCivilDate(schedule.startAt) ?? undatedScheduleDateKey;
}

/// Explicit display state for a schedule's civil time.
///
/// Canonical local fields win. A canonical date with no time is all-day. A
/// missing date is undated. Legacy instants are Korean time, in whichever offset
/// the server writes them; midnight is a real `00:00`, not an all-day marker.
String scheduleTimeLabel(ScheduleItem schedule) {
  final localDate = _nonEmpty(schedule.localStartDate);
  if (localDate != null) {
    return ZonedScheduleTime.minutes(_nonEmpty(schedule.localStartTime)) ?? '종일';
  }
  if (_legacyCivilDate(schedule.startAt) == null) return '날짜 미정';
  return _legacyCivilTime(schedule.startAt) ?? '시간 미정';
}

/// 시각까지 정한 일정인지.
bool scheduleHasTime(ScheduleItem schedule) =>
    _nonEmpty(schedule.localStartDate) != null
        ? _nonEmpty(schedule.localStartTime) != null
        : _legacyCivilTime(schedule.startAt) != null;

String scheduleFullDateLabel(ScheduleItem schedule) {
  final day =
      _nonEmpty(schedule.localStartDate) ?? _legacyCivilDate(schedule.startAt);
  if (day == null) return '날짜 미정';
  try {
    final parsed = DateTime.parse(day);
    final month = parsed.month.toString().padLeft(2, '0');
    final date = parsed.day.toString().padLeft(2, '0');
    return '${parsed.year}.$month.$date (${weekdayKo(parsed)})';
  } catch (_) {
    return '날짜 형식 오류';
  }
}

bool scheduleIsUndated(ScheduleItem schedule) =>
    scheduleDateKey(schedule) == undatedScheduleDateKey;

bool scheduleIsAllDay(ScheduleItem schedule) =>
    _nonEmpty(schedule.localStartDate) != null &&
    _nonEmpty(schedule.localStartTime) == null;

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String? _legacyCivilDate(String? instant) {
  final value = inKoreanTime(instant);
  if (value == null || value.length < 10) return null;
  final candidate = value.substring(0, 10);
  try {
    final parsed = DateTime.parse(candidate);
    if (parsed.toIso8601String().substring(0, 10) != candidate) return null;
    return candidate;
  } catch (_) {
    return null;
  }
}

String? _legacyCivilTime(String? instant) {
  final value = inKoreanTime(instant);
  if (value == null || value.length < 16) return null;
  final separator = value[10];
  if (separator != 'T' && separator != ' ') return null;
  final candidate = value.substring(11, 16);
  final parts = candidate.split(':');
  if (parts.length != 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null || hour > 23 || minute > 59) return null;
  return candidate;
}

String buildScheduleDateTime(String day, String? time) {
  final selectedTime = (time == null || time.isEmpty) ? '00:00' : time;
  final localDate = DateTime.parse('${day}T$selectedTime:00');
  final offset = localDate.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final absOffset = offset.abs();
  final hours = absOffset.inHours.toString().padLeft(2, '0');
  final minutes = (absOffset.inMinutes % 60).toString().padLeft(2, '0');
  return '${day}T$selectedTime:00$sign$hours:$minutes';
}

String placeCategoryLabel(String? category) {
  switch ((category ?? '').toLowerCase()) {
    case 'airport':
      return '공항';
    case 'accommodation':
      return '숙소';
    case 'restaurant':
      return '음식점';
    case 'cafe':
      return '카페';
    case 'landmark':
      return '관광지';
    case 'shopping':
      return '쇼핑';
    case 'transport':
      return '교통';
    default:
      return '기타';
  }
}

String placeCategoryIcon(String category) {
  switch (category.toLowerCase()) {
    case 'airport':
    case 'transport':
    case 'flight':
      return '✈';
    case 'accommodation':
    case 'hotel':
    case 'lodging':
      return 'H';
    case 'restaurant':
    case 'food':
      return 'F';
    case 'cafe':
      return 'C';
    case 'landmark':
    case 'sightseeing':
    case 'attraction':
      return 'L';
    case 'shopping':
      return 'S';
    default:
      return 'P';
  }
}

String currencySymbol(String currency) {
  if (currency == 'JPY') return '¥';
  if (currency == 'USD') return r'$';
  return '₩';
}
