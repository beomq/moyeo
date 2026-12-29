import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/viewmodels/place_ratings_viewmodel.dart';

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../support/golden_fonts.dart';
import 'touch_size_fixture.dart';

class _Ratings extends PlaceRatingsViewModel {
  @override
  Future<List<PlaceRating>> build(String arg) async => const [
    PlaceRating(userId: 'friend', rating: 5, name: '바다', avatarUrl: ''),
  ];
}

Future<void> _open(TouchApp app) => app.open(
  home: const TripScheduleDetailScreen(
    tripId: profileTrip,
    scheduleId: 'visit-1',
  ),
  overrides: [placeRatingsViewModelProvider.overrideWith(_Ratings.new)],
);

/// 위쪽 안전 영역이 47일 때와 없을 때 [titles]와 그 목록의 첫 줄 사이가 같은지 본다.
Future<void> _expectSameGaps(
  WidgetTester tester,
  Map<String, Finder> titles,
) async {
  Future<Map<String, double>> gaps() async {
    await tester.pumpAndSettle();
    return {
      for (final MapEntry(key: title, value: first) in titles.entries)
        title:
            tester.getRect(first).top -
            tester.getRect(find.text(title, skipOffstage: false)).bottom,
    };
  }

  expect(tester.view.padding.top, 47);
  final below = await gaps();
  tester.view.padding = const FakeViewPadding(bottom: 34);
  expect(below, await gaps());
}

void main() {
  setUpAll(loadGoldenFonts);

  touchTest(
    '평가, 링크, 경비, 사진은 위쪽 안전 영역만큼 내려가지 않는다',
    sizes: [const Size(390, 844)],
    (tester, app) async {
      app.server
        ..expenseSchedule = 'visit-1'
        ..photos = schedulePhotos(3)
        ..schedules = [
          visit(1, '09:30', '우에노 공원', place: 'cafe')
            ..['description'] = jsonEncode({
              'links': [
                {
                  'type': 'blog',
                  'url': 'https://one.example/a',
                  'comment': '야경',
                },
              ],
            }),
        ];
      await _open(app);
      final photo = find.byWidgetPredicate(
        (widget) =>
            widget is AppNetworkImage &&
            widget.imageUrl.endsWith('/small-0.jpg'),
      );
      await app.show(photo);
      await _expectSameGaps(tester, {
        '동행자 평가 피드백': find.text('바다', skipOffstage: false),
        '🔗 관련 공유 링크': find.text('야경', skipOffstage: false),
        '연동 경비 지출': find.text('공동 식사', skipOffstage: false),
        '일정 사진첩': photo,
      });
    },
  );

  touchTest('투표한 사람은 위쪽 안전 영역만큼 내려가지 않는다', sizes: [const Size(390, 844)], (
    tester,
    app,
  ) async {
    app.server
      ..votes = [
        {
          'id': 'vote',
          'trip_id': profileTrip,
          'schedule_id': 'visit-1',
          'user_id': profileViewer,
          'vote': true,
          'created_at': stamp,
          'updated_at': stamp,
        },
      ]
      ..schedules = [visit(1, null, '시부야 스카이', status: 'wishlist')];
    await _open(app);
    await _expectSameGaps(tester, {
      '참여 현황': find.text('하늘', skipOffstage: false),
    });
  });
}
