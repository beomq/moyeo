import 'dart:convert';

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
  final coverMatch = RegExp(r'^\[coverImage:\s*[^\]]+\]\s*').firstMatch(result);
  if (coverMatch != null) {
    result = result.substring(coverMatch.end);
  }
  if (result.startsWith('wishlist_memo:')) {
    result = result.substring('wishlist_memo:'.length);
  }
  return result.trim();
}

List<DateTime> getTripDays(String startDate, String endDate) {
  try {
    final start = DateTime.parse(startDate);
    final end = DateTime.parse(endDate);
    final days = <DateTime>[];

    for (
      var cursor = start;
      !cursor.isAfter(end);
      cursor = cursor.add(const Duration(days: 1))
    ) {
      days.add(cursor);
      if (days.length >= 366) break;
    }

    return days.isEmpty ? [start] : days;
  } catch (_) {
    return [DateTime.now()];
  }
}

String dateKey(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

String weekdayKo(DateTime date) {
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  return weekdays[date.weekday - 1];
}

String scheduleDateKey(ScheduleItem schedule, String fallbackDate) {
  if (schedule.startAt.isEmpty) return fallbackDate;
  try {
    final parsed = DateTime.parse(schedule.startAt);
    final kst = parsed.toUtc().add(const Duration(hours: 9));
    final month = kst.month.toString().padLeft(2, '0');
    final day = kst.day.toString().padLeft(2, '0');
    return '${kst.year}-$month-$day';
  } catch (_) {
    if (schedule.startAt.length >= 10) {
      return schedule.startAt.substring(0, 10);
    }
  }
  return fallbackDate;
}

String scheduleTimeLabel(ScheduleItem schedule) {
  if (schedule.startAt.isEmpty) return '';
  try {
    final parsed = DateTime.parse(schedule.startAt);

    // ISO 8601 형식 문자열에 타임존 표시(Z 또는 +/-)가 없다면 그대로 시간 추출
    if (!schedule.startAt.contains('Z') &&
        !schedule.startAt.contains('+') &&
        schedule.startAt.split('-').length < 4) {
      final tIndex = schedule.startAt.indexOf('T');
      if (tIndex >= 0 && schedule.startAt.length >= tIndex + 6) {
        final timePart = schedule.startAt.substring(tIndex + 1, tIndex + 6);
        if (timePart == '00:00') return '';
        return timePart;
      }
      return '';
    }

    final kst = parsed.toUtc().add(const Duration(hours: 9));
    if (kst.hour == 0 && kst.minute == 0) {
      return '';
    }
    final hour = kst.hour.toString().padLeft(2, '0');
    final minute = kst.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  } catch (_) {}
  return '';
}

String scheduleFullDateLabel(ScheduleItem schedule) {
  if (schedule.startAt.isEmpty) return '날짜 미정';
  try {
    final parsed = DateTime.parse(schedule.startAt);
    final kst = parsed.toUtc().add(const Duration(hours: 9));
    final month = kst.month.toString().padLeft(2, '0');
    final day = kst.day.toString().padLeft(2, '0');
    return '${kst.year}.$month.$day (${weekdayKo(kst)})';
  } catch (_) {
    if (schedule.startAt.length < 10) return '날짜 미정';
    try {
      final parsed = DateTime.parse(schedule.startAt.substring(0, 10));
      final month = parsed.month.toString().padLeft(2, '0');
      final day = parsed.day.toString().padLeft(2, '0');
      return '${parsed.year}.$month.$day (${weekdayKo(parsed)})';
    } catch (_) {
      return '날짜 형식 오류';
    }
  }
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
