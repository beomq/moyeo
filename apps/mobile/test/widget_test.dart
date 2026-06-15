import 'package:flutter_test/flutter_test.dart';

import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/trips/widgets/schedule_ui_helpers.dart';

void main() {
  ScheduleItem scheduleWithStartAt(String startAt) {
    return ScheduleItem(
      id: 'schedule-1',
      tripId: 'trip-1',
      title: '오사카성',
      description: '',
      startAt: startAt,
      endAt: startAt,
      sortOrder: 1,
      createdBy: 'user-1',
      status: 'confirmed',
    );
  }

  test(
    'buildScheduleDateTime keeps selected local time with explicit offset',
    () {
      final result = buildScheduleDateTime('2026-07-10', '09:30');

      expect(result, startsWith('2026-07-10T09:30:00'));
      expect(RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(result), isTrue);
    },
  );

  test('scheduleTimeLabel treats midnight as unspecified time', () {
    expect(
      scheduleTimeLabel(scheduleWithStartAt('2026-07-10T00:00:00+09:00')),
      '시간 미지정',
    );
    expect(
      scheduleTimeLabel(scheduleWithStartAt('2026-07-10T14:05:00+09:00')),
      '14:05',
    );
  });

  test('parseScheduleMeta supports memo and related links payload', () {
    final meta = parseScheduleMeta(
      '{"memo":"점심 후보","links":[{"type":"blog","url":"https://example.com","comment":"리뷰"}]}',
    );

    expect(meta.memo, '점심 후보');
    expect(meta.links, hasLength(1));
    expect(meta.links.first['type'], 'blog');
  });

  test('parseScheduleMeta strips cover image and legacy wishlist memo markup',
      () {
    expect(
      parseScheduleMeta('[coverImage: trip-assets/example.webp]\n라멘 후보').memo,
      '라멘 후보',
    );
    expect(parseScheduleMeta('wishlist_memo:돈키호테 쇼핑').memo, '돈키호테 쇼핑');
    expect(
      parseScheduleMeta(
              '{"memo":"[coverImage: trip-assets/example.webp]\\n카페 후보"}')
          .memo,
      '카페 후보',
    );
  });

  test('getTripDays returns an inclusive date range', () {
    final days = getTripDays('2026-07-10', '2026-07-12');

    expect(days.map(dateKey), ['2026-07-10', '2026-07-11', '2026-07-12']);
  });
}
