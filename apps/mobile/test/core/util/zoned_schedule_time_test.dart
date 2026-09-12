import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';

void main() {
  group('ZonedScheduleTime', () {
    test('uses the offset for the requested IANA zone and date', () {
      expect(
        ZonedScheduleTime.toUtcIso8601(
          localDate: '2026-07-15',
          localTime: '09:30:00',
          timezone: 'America/New_York',
        ),
        '2026-07-15T13:30:00.000Z',
      );
      expect(
        ZonedScheduleTime.toUtcIso8601(
          localDate: '2026-01-15',
          localTime: '09:30:00',
          timezone: 'America/New_York',
        ),
        '2026-01-15T14:30:00.000Z',
      );
    });

    test('preserves date-line crossings as the matching UTC instant', () {
      expect(
        ZonedScheduleTime.toUtcIso8601(
          localDate: '2026-01-02',
          localTime: '00:15:00',
          timezone: 'Pacific/Kiritimati',
        ),
        '2026-01-01T10:15:00.000Z',
      );
    });

    test('rejects a nonexistent DST wall time', () {
      expect(
        () => ZonedScheduleTime.toUtcIso8601(
          localDate: '2026-03-08',
          localTime: '02:30:00',
          timezone: 'America/New_York',
        ),
        throwsFormatException,
      );
    });

    test('does not manufacture an instant for unknown or all-day dates', () {
      expect(
        ZonedScheduleTime.toUtcIso8601(
          localDate: null,
          localTime: null,
          timezone: null,
        ),
        isNull,
      );
      expect(
        ZonedScheduleTime.toUtcIso8601(
          localDate: null,
          localTime: null,
          timezone: 'Europe/Rome',
        ),
        isNull,
      );
      expect(
        ZonedScheduleTime.toUtcIso8601(
          localDate: '2026-10-03',
          localTime: null,
          timezone: 'Asia/Seoul',
        ),
        isNull,
      );
    });

    test('rejects incomplete wall-time shapes and unknown zones', () {
      expect(
        () => ZonedScheduleTime.toUtcIso8601(
          localDate: null,
          localTime: '09:00:00',
          timezone: 'Asia/Seoul',
        ),
        throwsFormatException,
      );
      expect(
        () => ZonedScheduleTime.toUtcIso8601(
          localDate: '2026-10-03',
          localTime: '09:00:00',
          timezone: 'Mars/Olympus',
        ),
        throwsFormatException,
      );
      expect(
        () => ZonedScheduleTime.toUtcIso8601(
          localDate: null,
          localTime: null,
          timezone: 'Mars/Olympus',
        ),
        throwsFormatException,
      );
    });
  });
}
