import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/trip_list/widgets/add_trip_dialog.dart';
import 'package:moyeo/presentation/trip_list/widgets/main_trip_card.dart';
import 'package:moyeo/presentation/trip_list/widgets/sub_trip_card.dart';
import 'package:moyeo/presentation/trip_list/widgets/trip_invite_dialog.dart';

import '../../support/golden_fonts.dart';

class _Trips extends Fake implements TripRepository {
  _Trips(this.trips);
  final List<Trip> trips;
  final people = Completer<Result<List<TripMember>, Exception>>();
  int reads = 0;
  final requests = <String>[];

  @override
  Future<Result<List<Trip>, Exception>> listTrips() async {
    reads++;
    return Result.success(trips);
  }

  @override
  Future<Result<List<TripMember>, Exception>> listAcceptedTripMembers(
    String tripId,
  ) {
    requests.add(tripId);
    return people.future;
  }
}

Trip _trip(String name, int offset) {
  final now = DateTime.now();
  String day(int n) =>
      DateTime(
        now.year,
        now.month,
        now.day + n,
      ).toIso8601String().split('T').first;
  return Trip(
    id: name,
    title: name,
    startDate: day(offset),
    endDate: day(offset + 2),
    description: '',
    baseCurrency: 'KRW',
  );
}

const _duo = Size(466, 678);

Future<void> _open(
  WidgetTester t,
  _Trips trips, {
  Size size = _duo,
  double scale = 1,
  bool dark = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  if (size == _duo) {
    t.view.padding =
        t.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
  }
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(null),
        tripRepositoryProvider.overrideWithValue(trips),
        notificationUnreadCountProvider.overrideWithValue(0),
      ],
      child: MaterialApp(
        theme: dark ? darkTheme : lightTheme,
        builder: (context, child) => applyAppTextScale(context, child!),
        home: const TripListScreen(),
      ),
    ),
  );
  await t.pumpAndSettle();
}

final _create = find.widgetWithText(ElevatedButton, '새 여행 만들기');
final _join = find.widgetWithText(OutlinedButton, '초대 코드로 참여');

void main() {
  setUpAll(loadGoldenFonts);
  final live = _trip('도쿄와 요코하마 겨울 여행', -1);
  final next = _trip('제주 여행', 40);
  final past = _trip('강릉 여행', -20);
  final five = [live, next, _trip('부산 여행', 50), past, _trip('서울 여행', -80)];
  final long = _trip('하늘이네와 바다네가 함께 떠나는 오사카와 교토 벚꽃 여행', 12);
  testWidgets('새 여행 창은 화면을 채우고 버튼은 안전 영역 안에 둔다', (t) async {
    await _open(t, _Trips([]));
    await t.tap(_create);
    await t.pumpAndSettle();

    expect(t.getRect(find.byType(AddTripDialog)), Offset.zero & _duo);
    final submit = t.getRect(find.byKey(const Key('create-trip-submit')));
    expect(submit.right, lessThanOrEqualTo(_duo.width - 84));
    expect(submit.bottom, lessThanOrEqualTo(_duo.height - 34));
  });

  for (final (action, dialog) in [
    (_create, AddTripDialog),
    (_join, TripInviteDialog),
  ]) {
    for (final empty in [true, false]) {
      for (final twice in [false, true]) {
        testWidgets('$dialog 빈 목록=$empty 연속 누르기=$twice', (t) async {
          await _open(t, _Trips(empty ? [] : five));
          final box = t.getRect(action);
          expect(box.height, greaterThanOrEqualTo(44));
          final point =
              twice
                  ? box.centerRight - const Offset(1, 0)
                  : box.centerLeft + const Offset(1, 0);
          await t.tapAt(point);
          if (twice) await t.tapAt(point);
          await t.pumpAndSettle();
          expect(find.byType(dialog, skipOffstage: false), findsOneWidget);
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(find.byType(Dialog, skipOffstage: false), findsNothing);
        });
      }
    }
  }

  testWidgets('함께 가는 사람을 읽지 못하면 더 기다리게 하거나 다시 요청하지 않는다', (t) async {
    final trips = _Trips([live]);
    await _open(t, trips);
    expect(find.text('함께 가는 사람을 불러오는 중이에요'), findsOneWidget);
    trips.people.complete(Result.failure(Exception('offline')));
    await t.pumpAndSettle();
    expect(find.text('함께 가는 사람을 불러오지 못했어요.'), findsOneWidget);
    expect(find.textContaining('불러오는 중'), findsNothing);
    expect(trips.requests, [live.id]);
  });

  for (final trips in <List<Trip>>[
    [],
    [next],
    five,
    [past],
    [long, next, past],
  ]) {
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      _duo,
      Size(669, 951),
    ]) {
      for (final scale in [1.0, 1.2]) {
        for (final dark in [true, false]) {
          testWidgets(
            '${trips.length}건 ${trips.firstOrNull?.id} $size $scale dark=$dark',
            (t) async {
              final repo = _Trips(trips)
                ..people.complete(const Result.success([]));
              await _open(t, repo, size: size, scale: scale, dark: dark);
              final a = t.getRect(_create);
              final b = t.getRect(_join);
              expect(
                a.top,
                greaterThan(t.getBottomLeft(find.text('나의 여행')).dy),
              );
              if (size.width == 320) {
                expect(a.bottom, lessThan(b.top));
              } else {
                expect(a.top, b.top);
                expect(a.right, lessThan(b.left));
              }
              expect(find.byIcon(Icons.add_link), findsNothing);
              expect(
                find.textContaining(
                  RegExp(
                    'CURATED JOURNEYS|LIVE NOW|로컬 저널|감성 지도|동행 중|동행자 없음|등록된 여행|초대 링크로 참여|진행 중 /|완료됨|Tokyo|Jeju|Osaka',
                  ),
                ),
                findsNothing,
              );
              final main = trips.isNotEmpty && trips.first != past;
              expect(repo.reads, 1);
              expect(repo.requests, [if (main) trips.first.id]);
              if (main) {
                expect(
                  find.text(trips.first == live ? '진행 중인 여행' : '가장 가까운 여행'),
                  findsOneWidget,
                );
                expect(find.text('함께 가는 사람 없음'), findsOneWidget);
              } else if (trips.isEmpty) {
                expect(
                  t.getBottomLeft(find.text('새 여행을 만들거나 초대 코드로 참여할 수 있어요')).dy,
                  lessThan(a.top),
                );
              } else {
                expect(find.text('여행 종료'), findsOneWidget);
              }
              void checkBounds() {
                for (final type in [
                  ElevatedButton,
                  OutlinedButton,
                  MainTripCard,
                  SubTripCard,
                  RichText,
                  Icon,
                ]) {
                  for (final e in find.byType(type).evaluate()) {
                    final box = e.renderObject! as RenderBox;
                    expect(
                      box.localToGlobal(box.size.topRight(Offset.zero)).dx,
                      lessThanOrEqualTo(size == _duo ? 382 : size.width),
                      reason: '$type',
                    );
                  }
                }
              }

              checkBounds();
              if (trips.length == 5) {
                await t.drag(find.byType(ListView), const Offset(0, -650));
                await t.pumpAndSettle();
                expect(t.getTopLeft(find.text('나의 여행')).dy, lessThan(a.top));
                if (size.height < 900) {
                  expect(_create.hitTestable(), findsNothing);
                  expect(_join.hitTestable(), findsNothing);
                }
                expect(find.text('서울 여행').hitTestable(), findsOneWidget);
                checkBounds();
              }
            },
          );
        }
      }
    }
  }
}
