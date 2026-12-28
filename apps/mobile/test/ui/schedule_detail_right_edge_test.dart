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

/// 접은 Duo의 오른쪽 84는 시계와 배터리 자리라 읽거나 누를 수 없다.
const _reachable = 466 - 84;

class _Ratings extends PlaceRatingsViewModel {
  @override
  Future<List<PlaceRating>> build(String arg) async => const [];
}

bool _readOrPressed(Widget widget) => switch (widget) {
  RichText() || EditableText() || InputDecorator() => true,
  InkResponse(:final onTap) => onTap != null,
  GestureDetector(:final onTap) => onTap != null,
  _ => false,
};

/// 지금 만들어진 글자, 입력칸, 버튼이 모두 [_reachable] 안에 있는지 본다.
void _expectReachable(WidgetTester tester, String place) {
  final hidden = <String>[];
  for (final element in find.byWidgetPredicate(_readOrPressed).evaluate()) {
    final box = element.renderObject! as RenderBox;
    final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
    if (right <= _reachable || box.size.isEmpty) continue;
    final text = switch (element.widget) {
      RichText(:final text) => text.toPlainText(),
      final widget => '${widget.runtimeType}',
    };
    hidden.add('$text ${right.toStringAsFixed(1)}');
  }
  expect(hidden, isEmpty, reason: place);
}

Future<void> _open(TouchApp app) => app.open(
  home: const TripScheduleDetailScreen(
    tripId: profileTrip,
    scheduleId: 'visit-1',
  ),
  overrides: [placeRatingsViewModelProvider.overrideWith(_Ratings.new)],
);

void main() {
  setUpAll(loadGoldenFonts);

  for (final dark in [false, true]) {
    final theme = dark ? '어둡게' : '밝게';

    touchTest('확정 일정의 상세와 여기서 여는 창은 오른쪽 84를 비운다 · $theme', sizes: [duo], (
      tester,
      app,
    ) async {
      app
        ..dark = dark
        ..server.photos = schedulePhotos(6)
        ..server.schedules = [
          visit(1, '09:30', '우에노 공원에서 아침 산책하고 박물관까지 걷기', place: 'cafe')
            ..['description'] = jsonEncode({
              'memo': '연못을 한 바퀴 돌고 동물원 앞에서 모두 만나요. 늦으면 먼저 표를 사 두기로 했어요.',
              'links': [
                {
                  'type': 'blog',
                  'url': 'https://one.example/ueno-park-morning-walk-guide',
                  'comment': '우에노 공원을 아침에 걷기 좋은 길과 문 여는 시간',
                },
              ],
            }),
        ];
      await _open(app);
      _expectReachable(tester, '첫 화면');

      final camera = button(find.byIcon(Icons.camera_alt_rounded));
      expect(
        reach(tester.getRect(camera)).right,
        lessThanOrEqualTo(_reachable),
      );
      await app.edges(camera, (side) {
        expect(app.server.picker.opened, 1, reason: side);
        app.server.picker.opened = 0;
      });

      for (final (opener, window) in [
        (find.byIcon(Icons.edit_rounded), '일정 정보 수정'),
        (
          find.byIcon(Icons.delete_outline_rounded).first,
          '정말로 이 일정을 삭제하시겠습니까?',
        ),
        (find.text('연동 경비 추가 💰'), '지출 내용 *'),
      ]) {
        await app.press(tester.getCenter(opener));
        expect(find.text(window), findsOneWidget);
        _expectReachable(tester, window);
        await app.back();
      }

      await app.tap(find.text('+ 추가').first);
      expect(find.text('링크 URL *'), findsOneWidget);
      _expectReachable(tester, '링크 추가');
      await app.back();

      await app.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppNetworkImage &&
              widget.imageUrl.endsWith('/small-0.jpg'),
        ),
      );
      expect(find.byType(InteractiveViewer), findsOneWidget);
      _expectReachable(tester, '크게 본 사진');
      expect(app.server.writes, isEmpty);
    });

    touchTest('가고 싶은 곳의 상세와 확정하는 창은 오른쪽 84를 비운다 · $theme', sizes: [duo], (
      tester,
      app,
    ) async {
      app
        ..dark = dark
        ..server.schedules = [
          visit(1, null, '시부야 스카이 전망대에서 해 지는 것 보기', status: 'wishlist'),
        ];
      await _open(app);
      _expectReachable(tester, '첫 화면');

      await app.press(tester.getCenter(find.text('일정으로 확정하기 📅')));
      expect(find.text('확정 완료'), findsOneWidget);
      _expectReachable(tester, '확정하는 창');
      await app.press(
        tester.getCenter(find.byIcon(Icons.access_time_rounded).last),
      );
      expect(find.byType(TimePickerDialog), findsOneWidget);
      _expectReachable(tester, '시각 고르기');
    });
  }
}
