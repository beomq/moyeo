import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/photos/viewmodels/trip_days.dart';

ScheduleItem _stop(String id, String day, String? time) => ScheduleItem(
  id: id,
  tripId: 'trip',
  title: id,
  description: '',
  startAt: null,
  endAt: null,
  sortOrder: 1,
  createdBy: 'me',
  status: 'confirmed',
  localStartDate: day,
  localStartTime: time,
);

/// 일정 추가 창은 시각만 저장하고 현지 날짜를 비워 둔다. 서버는 UTC로 답한다.
ScheduleItem _instant(String id, String startAt) => ScheduleItem(
  id: id,
  tripId: 'trip',
  title: id,
  description: '',
  startAt: startAt,
  endAt: null,
  sortOrder: 1,
  createdBy: 'me',
  status: 'confirmed',
);

Photo _photo(String id, {String? stop, String? takenAt}) => Photo(
  id: id,
  tripId: 'trip',
  scheduleId: stop,
  storagePath: '',
  uploadedBy: 'me',
  uploadedAt: '2026-12-30T00:00:00+00:00',
  lat: null,
  lng: null,
  takenAt: takenAt,
  displayUrl: '',
  thumbnailUrl: '',
);

TripWorkspace _trip(List<ScheduleItem> stops, List<Photo> photos) =>
    TripWorkspace(
      trip: const Trip(
        id: 'trip',
        title: '도쿄',
        startDate: '2026-12-27',
        endDate: '2026-12-29',
        description: '',
        baseCurrency: 'KRW',
      ),
      members: const [],
      places: const [],
      schedules: stops,
      expenses: const [],
      photos: photos,
      scheduleVotes: const [],
      shoppingItems: const [],
    );

void main() {
  test('사진은 이어 둔 일정의 날에, 없으면 찍은 날에 한 번만 나온다', () {
    final (:days, :undated) = tripDays(
      _trip(
        [
          _stop('저녁', '2026-12-28', '20:00:00'),
          _stop('아침', '2026-12-28', '08:00:00'),
          _stop('귀가', '2026-12-30', '08:00:00'),
        ],
        [
          _photo('늦게 찍은 아침', stop: '아침', takenAt: '2026-12-28T09:00:00+00:00'),
          _photo('먼저 찍은 아침', stop: '아침', takenAt: '2026-12-28T08:10:00+00:00'),
          _photo('이른 아침 산책', takenAt: '2026-12-28T05:30:00+00:00'),
          _photo('지운 일정의 사진', stop: '없음', takenAt: '2026-12-29T10:00:00+00:00'),
          _photo('여행 전 사진', takenAt: '2026-12-01T10:00:00+00:00'),
          _photo('날짜가 밖인 일정', stop: '귀가', takenAt: '2026-12-29T11:00:00+00:00'),
        ],
      ),
    );
    List<String> ids(List<Photo> photos) => [for (final p in photos) p.id];

    expect([for (final day in days) day.number], [1, 2, 3]);
    expect(
      [for (final s in days[1].stops) (s.stop.id, ids(s.photos).join(', '))],
      [('아침', '먼저 찍은 아침, 늦게 찍은 아침'), ('저녁', '')],
    );
    expect(ids(days[1].others), ['이른 아침 산책']);
    expect(ids(days[2].others), ['지운 일정의 사진', '날짜가 밖인 일정']);
    expect(ids(undated), ['여행 전 사진']);
  });

  test('시각만 있는 아침 아홉 시 전 일정도 그날에, 시각 순서로 나온다', () {
    final (:days, :undated) = tripDays(
      _trip(
        [
          _stop('점심', '2026-12-28', '12:00:00'),
          _instant('첫날 아침', '2026-12-26T23:30:00+00:00'),
          _instant('둘째 날 아침', '2026-12-27T22:00:00+00:00'),
          _stop('종일 자유', '2026-12-28', null),
        ],
        [
          _photo('첫날', stop: '첫날 아침', takenAt: '2026-12-27T08:40:00+00:00'),
          _photo('둘째 날', stop: '둘째 날 아침', takenAt: '2026-12-28T07:10:00+00:00'),
        ],
      ),
    );
    expect(
      [
        for (final day in days)
          [
            for (final s in day.stops)
              (s.stop.id, s.photos.map((p) => p.id).join()),
          ],
      ],
      [
        [('첫날 아침', '첫날')],
        [('둘째 날 아침', '둘째 날'), ('점심', ''), ('종일 자유', '')],
        <(String, String)>[],
      ],
    );
    expect(undated, isEmpty);
  });

  test('일정이 없는 사진은 찍은 곳의 날짜에 둔다', () {
    // 찍은 시각은 시간대 없이 저장되어 +00:00이 붙어도 그곳의 시각이다.
    final (:days, :undated) = tripDays(
      _trip(const [], [
        _photo('첫날 새벽', takenAt: '2026-12-27T00:10:00+00:00'),
        _photo('마지막 밤', takenAt: '2026-12-29T23:50:00+00:00'),
      ]),
    );
    expect(
      [for (final day in days) day.others.map((p) => p.id).join()],
      ['첫날 새벽', '', '마지막 밤'],
    );
    expect(undated, isEmpty);
  });
}
