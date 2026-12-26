import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

void main() {
  // Run with TZ=America/New_York, America/Santiago and Pacific/Apia.
  for (final dates in [
    ['2026-03-07', '2026-03-08', '2026-03-09'],
    ['2026-10-31', '2026-11-01', '2026-11-02'],
    ['2026-09-05', '2026-09-06', '2026-09-07'],
    ['2011-12-30', '2011-12-31', '2012-01-01'],
  ]) {
    test('each trip day appears once across ${dates[1]}', () {
      final days = getTripDays(dates.first, dates.last);

      expect(days.map(dateKey), dates);
    });
  }

  test('date choices are calendar days even when midnight is skipped', () {
    final days = getTripDays('2026-09-06', '2026-09-07');

    expect(days, [DateTime.utc(2026, 9, 6), DateTime.utc(2026, 9, 7)]);
  });

  test('only the uncapped wishlist includes days past the first 366', () {
    const start = '2024-01-01';
    const end = '2025-01-01';

    expect(dateKey(getTripDays(start, end).last), '2024-12-31');
    expect(dateKey(getTripDays(start, end, limit: null).last), end);
  });
}
