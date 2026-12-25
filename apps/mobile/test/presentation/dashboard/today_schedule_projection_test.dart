import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/today_schedule_projection.dart';

void main() {
  test('today follows each recorded timezone and never assigns an undated item', () {
    final result = projectTodaySchedules(
      _workspace([
        _schedule('tokyo', date: '2026-09-13', time: '00:00:00', zone: 'Asia/Tokyo')
            .copyWith(startAt: '2026-09-12T15:00:00Z'),
        _schedule('los-angeles', date: '2026-09-12', time: '19:30:00', zone: 'America/Los_Angeles')
            .copyWith(startAt: '2026-09-13T02:30:00Z', sortOrder: 1),
        _schedule('undated'),
      ]),
      now: DateTime.utc(2026, 9, 12, 23, 30),
    );
    expect(result.map((entry) => entry.schedule.id), ['tokyo', 'los-angeles']);
    expect(result.map((entry) => entry.timeLabel), ['00:00', '19:30']);
    expect(result.map((entry) => entry.dayNumber), [2, 1]);
  });

  test('all-day entries remain untimed and legacy instants remain readable', () {
    final legacy = _schedule('legacy').copyWith(
      startAt: '2026-09-12T09:15:00',
      endAt: '2026-09-12T09:15:00',
      sortOrder: 1,
    );
    final result = projectTodaySchedules(
      _workspace([
        _schedule('all-day', date: '2026-09-12', zone: 'Europe/Rome'),
        legacy,
      ]),
      now: DateTime.utc(2026, 9, 12, 12),
    );
    expect(result.map((entry) => entry.timeLabel), ['시간 미정', '09:15']);
  });

  test('legacy instants answered in UTC stand on their Korean day', () {
    final result = projectTodaySchedules(
      _workspace([
        _schedule('early').copyWith(startAt: '2026-09-12T22:00:00+00:00'),
        _schedule('no-time').copyWith(
          startAt: '2026-09-12T15:00:00+00:00', sortOrder: 1),
        _schedule('day-before').copyWith(startAt: '2026-09-12T14:00:00+00:00'),
      ]),
      now: DateTime.utc(2026, 9, 12, 23),
    );
    expect(result.map((entry) => entry.schedule.id), ['early', 'no-time']);
    expect(result.map((entry) => entry.timeLabel), ['07:00', '시간 미정']);
    expect(result.map((entry) => entry.dayNumber), [2, 2]);
  });
}

ScheduleItem _schedule(String id, {String? date, String? time, String? zone}) =>
    ScheduleItem(
      id: id, tripId: 'trip', title: id, description: '',
      startAt: null, endAt: null, sortOrder: 0, createdBy: 'owner',
      status: 'confirmed', localStartDate: date, localStartTime: time,
      timezone: zone,
    );

TripWorkspace _workspace(List<ScheduleItem> schedules) => TripWorkspace(
  trip: const Trip(
    id: 'trip', title: '여행', startDate: '2026-09-12',
    endDate: '2026-09-20', description: '', baseCurrency: 'KRW',
  ),
  members: [], places: [], schedules: schedules, expenses: [],
  photos: [], scheduleVotes: [], shoppingItems: [],
);
