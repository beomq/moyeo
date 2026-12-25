import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/korean_schedule_time.dart';

void main() {
  for (final sample in const [
    // As PostgREST answers, whatever the zone of the database is.
    ('2026-07-10T01:00:00+00:00', '2026-07-10T10:00:00+09:00'),
    ('2026-07-10T10:00:00+09:00', '2026-07-10T10:00:00+09:00'),
    ('2026-07-09T21:00:00-04:00', '2026-07-10T10:00:00+09:00'),
    ('2026-07-10 01:00:00+00', '2026-07-10T10:00:00+09:00'),
    // As the app itself writes it.
    ('2026-07-10T01:00:00.000Z', '2026-07-10T10:00:00+09:00'),
    ('2026-07-10T01:00:00.123456Z', '2026-07-10T10:00:00.123456+09:00'),
    // No time was chosen: midnight in Korea is the day before in UTC.
    ('2026-07-09T15:00:00+00:00', '2026-07-10T00:00:00+09:00'),
  ]) {
    final (written, korean) = sample;
    test('$written is $korean', () => expect(inKoreanTime(written), korean));
  }

  for (final written in const [
    null,
    '',
    '2026-07-10',
    '2026-07-10T10:00:00',
    'not a time',
  ]) {
    test('$written has no offset to go by and stays', () {
      expect(inKoreanTime(written), written);
    });
  }
}
