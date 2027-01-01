import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/place_clock.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/today_schedule_projection.dart';

/// 서울 여행. 시간대를 적지 않은 일정은 여행하는 곳의 시계로 읽는다.
final _inSeoul = PlaceClock([
  const TripStop(
    id: 'seoul',
    tripId: 'trip',
    destinationId: 'seoul',
    position: 1,
    localStartDate: null,
    localEndDate: null,
    timezone: 'Asia/Seoul',
    visitKind: 'planned',
    createdBy: null,
    createdAt: '',
    updatedAt: '',
    destination: null,
  ),
]);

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
      clock: _inSeoul,
    );
    expect(result.map((entry) => entry.schedule.id), ['early', 'no-time']);
    expect(result.map((entry) => entry.timeLabel), ['07:00', '시간 미정']);
    expect(result.map((entry) => entry.dayNumber), [2, 2]);
  });

  test('a trip whose start cannot be read keeps its visits without a day number', () {
    final workspace = _workspace([
      _schedule('today', date: '2026-09-12', time: '10:00:00', zone: 'Asia/Seoul'),
    ]);
    final result = projectTodaySchedules(
      workspace.copyWith(trip: workspace.trip.copyWith(startDate: 'not-a-date')),
      now: DateTime.utc(2026, 9, 12, 3),
    );
    expect(result.single.dayNumber, isNull);
  });

  test('a visit in a zone nobody knows follows the phone instead of failing', () {
    final result = projectTodaySchedules(
      _workspace([
        _schedule('visit', date: '2026-09-12', time: '10:00:00', zone: 'Moon/Base'),
      ]),
      now: DateTime(2026, 9, 12, 9),
    );
    expect(result.single.timeLabel, '10:00');
  });

  test('a visit stays ahead until the second it starts and shows only minutes', () {
    final workspace = _workspace([
      _schedule('visit', date: '2026-09-12', time: '18:30:45', zone: 'Asia/Seoul'),
      _schedule('legacy').copyWith(
        startAt: '2026-09-12T09:30:45+00:00', sortOrder: 1),
    ]);
    final starts = DateTime.utc(2026, 9, 12, 9, 30, 45);
    final before = starts.subtract(const Duration(seconds: 1));
    final result = projectTodaySchedules(
      workspace,
      now: before,
      clock: _inSeoul,
    );

    expect(result.map((entry) => entry.timeLabel), ['18:30', '18:30']);
    expect(result.map((entry) => entry.isAhead(before)), [true, true]);
    expect(result.map((entry) => entry.isAhead(starts)), [false, false]);
    expect(
      nextScheduleChange(
        workspace,
        now: before,
        clock: _inSeoul,
      )!.isAtSameMomentAs(starts),
      isTrue,
    );
  });

  test('visits of one minute stand in the order of their seconds', () {
    final today = projectTodaySchedules(
      _workspace([
        _schedule('later', date: '2026-09-12', time: '18:30:45', zone: 'Asia/Seoul'),
        _schedule('sooner', date: '2026-09-12', time: '18:30:10', zone: 'Asia/Seoul')
            .copyWith(sortOrder: 1),
      ]),
      now: DateTime.utc(2026, 9, 12, 9),
    );
    expect(today.map((entry) => entry.schedule.id), ['later', 'sooner']);
    expect(
      inStartOrder(today).map((entry) => entry.schedule.id),
      ['sooner', 'later'],
    );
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
