import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/place_clock.dart';
import 'package:moyeo/core/util/trip_timing.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/today_schedule_projection.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

const _paris = 'Europe/Paris',
    _seoul = 'Asia/Seoul',
    _newYork = 'America/New_York';

/// [zone]에서 [at]을 가리키는 시계를 가진 휴대폰의 지금.
DateTime _phone(String zone, String at) => ZonedScheduleTime.atLocation(
  instantIn(zone, calendarDay(at)!, at.substring(11), DateTime.utc(2026))!,
  zone,
);

TripStop _stop(String id, int position, String zone, String from, String to) =>
    TripStop(
      id: id,
      tripId: 'trip',
      destinationId: id,
      position: position,
      localStartDate: from,
      localEndDate: to,
      timezone: zone,
      visitKind: 'planned',
      createdBy: null,
      createdAt: '',
      updatedAt: '',
      destination: null,
    );

/// 일정 등록 창이 저장하는 그대로: 적은 숫자에 +09:00을 붙이고, 서버는 UTC로 답한다.
ScheduleItem _typed(String day, String time, {String? stop}) {
  final at = DateTime.parse('${day}T$time:00+09:00').toUtc().toIso8601String();
  return ScheduleItem(
    id: '$day $time',
    tripId: 'trip',
    title: '$day $time',
    description: '',
    startAt: at,
    endAt: at,
    sortOrder: 1,
    createdBy: 'me',
    status: 'confirmed',
    stopId: stop,
  );
}

TripWorkspace _trip(String start, String end, List<ScheduleItem> items) =>
    TripWorkspace(
      trip: Trip(
        id: 'trip',
        title: '여행',
        startDate: start,
        endDate: end,
        description: '',
        baseCurrency: 'KRW',
      ),
      members: const [],
      places: const [],
      schedules: items,
      photos: const [],
      expenses: const [],
      shoppingItems: const [],
      scheduleVotes: const [],
    );

List<String> _today(TripWorkspace trip, PlaceClock clock, DateTime now) => [
  for (final e in projectTodaySchedules(trip, now: now, clock: clock))
    e.timeLabel,
];

List<String> _ahead(TripWorkspace trip, PlaceClock clock, DateTime now) => [
  for (final e in inStartOrder(
    projectTodaySchedules(trip, now: now, clock: clock),
  ))
    if (e.isAhead(now)) e.timeLabel,
];

void main() {
  const day = '2026-12-28';
  final visits = _trip('2026-12-27', '2026-12-29', [
    for (final time in ['10:00', '13:00', '19:00']) _typed(day, time),
  ]);

  for (final city in [_paris, _seoul, _newYork]) {
    group('$city에서', () {
      final clock = PlaceClock([
        _stop('a', 1, city, '2026-12-27', '2026-12-29'),
      ]);
      for (final phone in {city, _seoul}) {
        test('적은 시각이 그곳의 시계다: 휴대폰은 $phone', () {
          // 같은 순간을 그곳에 있는 사람과 집에 있는 사람의 휴대폰으로 본다.
          DateTime at(String time) =>
              ZonedScheduleTime.atLocation(_phone(city, '$day $time'), phone);
          expect(_ahead(visits, clock, at('09:00')), [
            '10:00',
            '13:00',
            '19:00',
          ]);
          expect(_ahead(visits, clock, at('10:00')), ['13:00', '19:00']);
          expect(_ahead(visits, clock, at('17:00')), ['19:00']);
          expect(_today(visits, clock, at('00:00')), hasLength(3));
          expect(_today(visits, clock, at('23:59')), hasLength(3));
          expect(clock.today(at('00:00')), calendarDay(day));
          expect(clock.today(at('23:59')), calendarDay(day));
          final after = ZonedScheduleTime.atLocation(
            _phone(city, '2026-12-29 00:00'),
            phone,
          );
          expect(_today(visits, clock, after), isEmpty);
          expect(clock.today(after), calendarDay('2026-12-29'));
        });
      }
    });
  }

  test('예전에 적은 시각과 날짜는 어디서나 적은 숫자 그대로 보인다', () {
    for (final item in visits.schedules) {
      expect('${scheduleDateKey(item)} ${scheduleTimeLabel(item)}', item.title);
    }
    final early = _typed('2026-12-28', '07:30');
    expect(early.startAt, startsWith('2026-12-27T22:30'));
    expect(scheduleDateKey(early), '2026-12-28');
    expect(scheduleTimeLabel(early), '07:30');
  });

  test('도시를 모르면 휴대폰의 시계다', () {
    for (final city in [_paris, _seoul]) {
      final now = _phone(city, '$day 12:00');
      expect(_today(visits, PlaceClock.phone, now), hasLength(3));
      expect(PlaceClock.phone.today(now), calendarDay(day));
    }
  });

  group('도시가 둘이면', () {
    final clock = PlaceClock([
      _stop('ny', 2, _newYork, '2026-12-29', '2026-12-31'),
      _stop('paris', 1, _paris, '2026-12-27', '2026-12-29'),
    ]);
    final trip = _trip('2026-12-27', '2026-12-31', [
      _typed('2026-12-28', '10:00'),
      _typed('2026-12-29', '09:00'),
      _typed('2026-12-29', '20:00'),
      _typed('2026-12-30', '10:00'),
    ]);

    test('그날 머무는 도시의 시계로 본다', () {
      expect(_ahead(trip, clock, _phone(_paris, '2026-12-28 09:00')), [
        '10:00',
      ]);
      expect(_ahead(trip, clock, _phone(_newYork, '2026-12-30 09:00')), [
        '10:00',
      ]);
    });

    test('옮기는 날 저녁 일정은 도착한 뒤에도 남아 있다', () {
      expect(_ahead(trip, clock, _phone(_paris, '2026-12-29 08:00')), [
        '09:00',
        '20:00',
      ]);
      expect(_ahead(trip, clock, _phone(_newYork, '2026-12-29 18:00')), [
        '20:00',
      ]);
    });

    test('일정에 적힌 도시가 날짜보다 먼저다', () {
      final flight = _trip('2026-12-27', '2026-12-31', [
        _typed('2026-12-29', '20:00', stop: 'ny'),
      ]);
      // 서울에서는 2026-12-30 08:00, 뉴욕은 아직 29일 18:00이다.
      final home = ZonedScheduleTime.atLocation(
        _phone(_newYork, '2026-12-29 18:00'),
        _seoul,
      );
      expect(_ahead(flight, clock, home), ['20:00']);
    });
  });

  group('서머타임이 바뀌는 날', () {
    test('파리에서 앞당긴 날에도 시각과 하루가 맞다', () {
      const spring = '2027-03-28';
      final clock = PlaceClock([
        _stop('a', 1, _paris, '2027-03-27', '2027-03-29'),
      ]);
      final trip = _trip('2027-03-27', '2027-03-29', [
        // 이날 파리에 02:30은 없다. 시계가 건너뛴 뒤로 읽는다.
        _typed(spring, '02:30'),
        _typed(spring, '10:00'),
      ]);
      expect(_ahead(trip, clock, _phone(_paris, '$spring 01:59')), [
        '02:30',
        '10:00',
      ]);
      expect(_ahead(trip, clock, _phone(_paris, '$spring 03:31')), ['10:00']);
      expect(_ahead(trip, clock, _phone(_paris, '$spring 09:59')), ['10:00']);
      expect(_ahead(trip, clock, _phone(_paris, '$spring 10:00')), isEmpty);
      expect(
        clock.nextMidnight(_phone(_paris, '$spring 00:30')),
        DateTime.utc(2027, 3, 28, 22),
      );
    });

    test('뉴욕에서 늦춘 날에도 시각과 하루가 맞다', () {
      const fall = '2027-11-07';
      final clock = PlaceClock([
        _stop('a', 1, _newYork, '2027-11-06', '2027-11-08'),
      ]);
      final trip = _trip('2027-11-06', '2027-11-08', [_typed(fall, '10:00')]);
      expect(_ahead(trip, clock, _phone(_newYork, '$fall 09:59')), ['10:00']);
      expect(_ahead(trip, clock, _phone(_newYork, '$fall 10:00')), isEmpty);
      expect(
        clock.nextMidnight(_phone(_newYork, '$fall 00:30')),
        DateTime.utc(2027, 11, 8, 5),
      );
    });
  });

  group('여행의 시작과 끝', () {
    final clock = PlaceClock([
      _stop('a', 1, _newYork, '2026-12-27', '2026-12-29'),
    ]);
    TripTiming timing(DateTime now) => TripTiming.of(
      startDate: '2026-12-27',
      endDate: '2026-12-29',
      now: now,
      there: clock.today(now),
    );

    test('떠나는 날 아침 집에서는 이미 여행이고 첫날 일정이 오늘이다', () {
      // 뉴욕은 아직 26일 18:00이다.
      final morning = _phone(_seoul, '2026-12-27 08:00');
      expect(timing(morning).phase, TripPhase.during);
      final first = _trip('2026-12-27', '2026-12-29', [
        _typed('2026-12-27', '15:00'),
        _typed('2026-12-28', '10:00'),
      ]);
      expect(_ahead(first, clock, morning), ['15:00']);
      final before = timing(_phone(_seoul, '2026-12-26 23:00'));
      expect(before.phase, TripPhase.before);
      expect(before.daysUntilStart, 1);
    });

    test('그곳의 마지막 날이 끝나야 집에서도 끝난 여행이다', () {
      // 뉴욕 29일 20:00은 서울 30일 10:00이다.
      expect(
        timing(_phone(_seoul, '2026-12-30 10:00')).phase,
        TripPhase.during,
      );
      expect(timing(_phone(_seoul, '2026-12-30 14:00')).phase, TripPhase.after);
    });
  });

  group('떠나는 날', () {
    const first = '2026-12-27';
    final clock = PlaceClock([_stop('a', 1, _paris, first, '2026-12-29')]);
    final trip = _trip(first, '2026-12-29', [
      _typed(first, '07:00'),
      _typed(first, '19:00'),
      _typed('2026-12-28', '10:00'),
    ]);
    List<bool> elsewhere(DateTime now) => [
      for (final e in projectTodaySchedules(trip, now: now, clock: clock))
        e.elsewhere,
    ];

    test('집에 있는 동안은 집의 시계다', () {
      expect(_ahead(trip, clock, _phone(_seoul, '$first 06:59')), [
        '07:00',
        '19:00',
      ]);
      final afternoon = _phone(_seoul, '$first 14:00');
      expect(_ahead(trip, clock, afternoon), ['19:00']);
      expect(elsewhere(afternoon), [false, false]);
    });

    test('그곳에 닿으면 그곳의 시계다', () {
      final evening = _phone(_paris, '$first 18:00');
      expect(_ahead(trip, clock, evening), ['19:00']);
      expect(elsewhere(evening), [false, false]);
      expect(_ahead(trip, clock, _phone(_paris, '$first 19:00')), isEmpty);
    });

    test('도시나 시간대를 적은 첫날 일정은 그대로 그곳의 시계다', () {
      final own = _trip(first, '2026-12-29', [
        _typed(first, '13:00', stop: 'a'),
      ]);
      final home = _phone(_seoul, '$first 20:00');
      expect(_ahead(own, clock, home), ['13:00']);
      expect(
        projectTodaySchedules(own, now: home, clock: clock).single.elsewhere,
        isTrue,
      );
    });

    test('둘째 날부터는 집에서도 그곳의 시계다', () {
      final home = ZonedScheduleTime.atLocation(
        _phone(_paris, '2026-12-28 09:00'),
        _seoul,
      );
      expect(_ahead(trip, clock, home), ['10:00']);
      expect(elsewhere(home), [true]);
    });
  });

  for (final (zone, day) in [
    (_paris, '2027-07-10'),
    (_newYork, '2027-07-10'),
  ]) {
    test('겨울에 그곳에서 여름 여행을 보면 같은 시계다: $zone', () {
      final clock = PlaceClock([
        _stop('a', 1, zone, '2027-07-09', '2027-07-12'),
      ]);
      final date = calendarDay(day)!;
      final item = _typed(day, '10:00');
      expect(
        clock.elsewhere(item, date, _phone(zone, '2026-12-28 09:00')),
        isFalse,
      );
      expect(
        clock.elsewhere(item, date, _phone(_seoul, '2026-12-28 09:00')),
        isTrue,
      );
    });
  }

  test('도시의 시계가 다음에 바뀌는 순간에 다시 그린다', () {
    final clock = PlaceClock([
      _stop('a', 1, _paris, '2026-12-27', '2026-12-29'),
    ]);
    final home = ZonedScheduleTime.atLocation(
      _phone(_paris, '$day 09:30'),
      _seoul,
    );
    expect(
      nextScheduleChange(visits, now: home, clock: clock),
      DateTime.utc(2026, 12, 28, 9),
    );
    expect(clock.nextMidnight(home), DateTime.utc(2026, 12, 28, 23));
  });

  test('이름을 알 수 없는 시간대는 건너뛰고 다음 도시를 본다', () {
    final clock = PlaceClock([
      _stop('a', 1, 'Moon/Base', '2026-12-27', '2026-12-29'),
      _stop('b', 2, _paris, '2026-12-27', '2026-12-29'),
    ]);
    expect(_ahead(visits, clock, _phone(_paris, '$day 09:00')), hasLength(3));
  });
}
