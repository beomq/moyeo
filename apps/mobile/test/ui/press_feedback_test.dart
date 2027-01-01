import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/push_installation.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/notification_repository.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/notification/screens/notification_screen.dart';
import 'package:moyeo/presentation/profile/widgets/profile_info_card.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/viewmodels/place_ratings_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_photo_grid.dart';
import 'package:moyeo/presentation/workspace/screens/member_management_screen.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../presentation/global_trip/fake_global_trip_gateway.dart';
import '../support/golden_fonts.dart';
import 'press_fixture.dart';
import 'touch_size_fixture.dart';

class _Inbox extends Fake implements NotificationRepository {
  final read = <String>[];

  @override
  Future<int> unread(String user) async => 1;

  @override
  Future<List<NotificationItem>> page(
    String user,
    NotificationItem? after,
  ) async => [
    if (after == null)
      NotificationItem(
        id: 'note',
        userId: user,
        title: '새 일정이 생겼어요',
        body: '우에노 공원',
        url: '/trips/$profileTrip',
        dedupeKey: 'note',
        createdAt: stamp,
      ),
  ];

  @override
  Future<void> change(String user, String id, {required bool delete}) async =>
      read.add(id);
}

class _Unrated extends PlaceRatingsViewModel {
  @override
  Future<List<PlaceRating>> build(String arg) async => const [];
}

class _NoPush extends Fake implements PushSubscriptions {
  @override
  String? get current => profileViewer;
}

extension on TouchApp {
  /// [place]를 누르는 동안 모서리가 [radius]나 [corners]인 제 모양 안에만 표시가 난다. 밀어서
  /// 빠지면 지워지고 아무 일도 없으며, 대자마자 밀면 켜지지 않는다.
  Future<void> reacts(
    Finder place, {
    double radius = 0,
    BorderRadius? corners,
    EdgeInsets margin = EdgeInsets.zero,
  }) async {
    await show(place);
    final box = tester.getRect(place);
    final shape = (corners ?? BorderRadius.circular(radius)).toRRect(
      margin.deflateRect(box),
    );
    final reason = '$place $box';
    final rest = await Frame.of(tester);

    final finger = await holdAt(tester, shape.center);
    final changed = rest.changed(await Frame.of(tester));
    final spread = changed.where((dot) => !shape.inflate(1).contains(dot));
    expect(spread, isEmpty, reason: '모양 밖 $reason');
    expect(
      changed.length / (shape.width * shape.height),
      greaterThan(.4),
      reason: '표시가 없거나 가려짐 $reason',
    );
    await _slide(finger);
    await tester.pump(const Duration(milliseconds: 300));
    expect(inks(tester), isEmpty, reason: '밀어도 남음 $reason');
    await finger.up();
    await tester.pumpAndSettle();
    expect(rest.changed(await Frame.of(tester)), isEmpty, reason: '밀기 $reason');

    final flick = await tester.startGesture(shape.center);
    await tester.pump(const Duration(milliseconds: 50));
    await flick.moveBy(const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 150));
    expect(inks(tester), isEmpty, reason: '넘기다 켜짐 $reason');
    await flick.moveBy(const Offset(0, 30));
    await flick.up();
    await tester.pumpAndSettle();
  }

  /// 위로 60을 밀었다가 30을 되돌린다. 처음 30은 미는 손으로 알아보는 데 쓰인다.
  Future<void> _slide(TestGesture finger) async {
    for (final by in const [-30.0, -30.0, 30.0]) {
      await finger.moveBy(Offset(0, by));
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// 이 화면을 끝까지 내리며 눌리는 곳을 모두 눌러, 반응이 없거나 이웃까지
  /// 물들이는 곳을 찾는다.
  Future<void> everyPlaceReacts(String screen) async {
    final bad = <String>{};
    for (var page = 0; page < 8; page++) {
      final top = await Frame.of(tester);
      // 손을 떼면 머리글이 제자리로 움직이기도 해서 누를 때마다 다시 찾는다.
      final pressed = <Element>{};
      Pressable? next() =>
          pressables(
            tester,
          ).where((place) => pressed.add(place.element)).firstOrNull;
      for (var place = next(); place != null; place = next()) {
        final rest = await Frame.of(tester);
        final area = place.area.intersect(Offset.zero & size);
        final finger = await holdAt(tester, place.point);
        final changed = rest.changed(await Frame.of(tester));
        if (strangeMarks(tester).isNotEmpty) {
          bad.add('다른 표시: ${place.name} ${strangeMarks(tester)}');
        }
        final inside = changed.where(area.inflate(1).contains).length;
        if (inside < place.shown * .3) {
          bad.add('반응 없음: ${place.name} $area $inside/${place.shown}');
        }
        // 떠 있는 버튼은 누르면 제 그림자가 조금 커진다.
        if (changed.any((dot) => !area.inflate(6).contains(dot))) {
          bad.add('밖으로 번짐: ${place.name} $area');
        }
        await finger.cancel();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.dragFrom(
        Offset(size.width * .4, size.height * .7),
        Offset(0, -size.height * .4),
      );
      await tester.pumpAndSettle();
      if (top.changed(await Frame.of(tester)).isEmpty) break;
    }
    expect(bad, isEmpty, reason: screen);
  }
}

const _sizes = [Size(390, 844), duo];
const _closed = 999.0;

bool _bold(WidgetTester tester, Finder text) =>
    tester.widget<Text>(text).style!.fontWeight == FontWeight.bold;

Finder _within(Type owner) =>
    find
        .descendant(
          of: find.byType(owner),
          matching: find.byType(GestureDetector),
        )
        .first;

void main() {
  setUpAll(loadGoldenFonts);

  touchTest(
    '홈에서 누르는 곳이 모두 반응한다',
    (tester, app) async {
      app.server
        ..now = tokyo(28, 10)
        ..schedules = [visit(1, '09:30', '아침 식사', day: '2026-12-27')];
      await app.open();
      await app.everyPlaceReacts('홈');

      const corner = Radius.circular(16);
      await app.reacts(
        _within(DashboardFxCalculatorCard),
        corners: const BorderRadius.horizontal(right: corner),
      );
      await app.tap(_within(DashboardFxCalculatorCard));
      expect(find.byType(BottomSheet), findsOneWidget);
      await app.everyPlaceReacts('환율 계산기');
      await app.back();
      await app.reacts(
        _within(DashboardWeatherCard),
        corners: const BorderRadius.horizontal(left: corner),
      );

      final invite = button(find.text('멤버 초대'));
      await app.reacts(invite, radius: 20);
      await app.tap(invite);
      expect(find.text('멤버 초대하기'), findsOneWidget);
      for (final (role, meaning) in [
        ('보기만', '게스트로 들어와요.'),
        ('같이 고치기', '메이트로 들어와요.'),
      ]) {
        final option = button(find.text(role));
        await app.reacts(option, radius: 12);
        await app.tap(option);
        expect(find.textContaining(meaning), findsOneWidget);
        expect(
          tester.getSemantics(find.text(role)),
          isSemantics(isButton: true, isSelected: true, hasTapAction: true),
        );
      }
      await app.everyPlaceReacts('초대 역할');
      await app.back();

      await app.tap(find.text('공금 예산 현황 보기'));
      final treasurer = button(find.text('총무 설정'));
      await app.reacts(treasurer, radius: 4);
      await app.tap(treasurer);
      expect(find.text('총무 변경'), findsOneWidget);
      await app.everyPlaceReacts('총무 변경');
      await app.back();

      final all = button(find.text('전체보기'));
      await app.reacts(all, radius: 8);
      await app.tap(all);
      expect(find.byType(ScheduleDateSelector), findsOneWidget);
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '여행의 다섯 탭은 누른 탭만 반응한다',
    (tester, app) async {
      await app.open();
      const names = ['홈', '일정', '경비', '사진', '위시리스트'];
      for (final (index, name) in names.indexed) {
        final tab = button(
          find.descendant(
            of: find.byType(WorkspaceTabBar),
            matching: find.text(name),
          ),
        );
        final box = tester.getRect(tab);
        final rest = await Frame.of(tester);
        final finger = await holdAt(tester, box.center);
        final changed = rest.changed(await Frame.of(tester));
        expect(changed.length / (box.width * box.height), greaterThan(.4));
        expect(changed.where((dot) => !box.inflate(1).contains(dot)), isEmpty);
        await app._slide(finger);
        await tester.pump(const Duration(milliseconds: 300));
        expect(inks(tester), isEmpty);
        await finger.up();
        await tester.pumpAndSettle();
        final selected = tester.widget<WorkspaceTabBar>(
          find.byType(WorkspaceTabBar),
        );
        expect(selected.selectedIndex, index == 0 ? 0 : index - 1);
        await app.tab(name);
        expect(
          tester
              .widget<WorkspaceTabBar>(find.byType(WorkspaceTabBar))
              .selectedIndex,
          index,
        );
      }
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '일정에서 누르는 곳이 모두 반응한다',
    (tester, app) async {
      app.server.schedules = [
        ...fiveVisits,
        visit(6, null, '언젠가 갈 곳', zone: null)..['local_start_date'] = null,
        visit(8, null, '시부야 스카이', status: 'wishlist', place: 'cafe'),
      ];
      await app.open();
      await app.tab('일정');
      await app.reacts(
        find.byKey(const Key('schedule-reorder')),
        radius: 12,
        margin: const EdgeInsets.symmetric(vertical: 6),
      );
      await app.reacts(
        button(find.text('우에노 공원')),
        radius: 16,
        margin: const EdgeInsets.only(bottom: 12),
      );
      await app.tap(find.text('우에노 공원'));
      expect(app.openedPages, hasLength(1));
      await app.tap(find.byKey(const Key('schedule-reorder')));
      expect(app.openedPages, hasLength(2));
      await app.everyPlaceReacts('일정');

      await app.tap(
        find.descendant(
          of: find.byType(ScheduleDateSelector),
          matching: find.text('가고 싶은 곳'),
        ),
      );
      await app.reacts(
        button(find.text('시부야 스카이')),
        radius: 16,
        margin: const EdgeInsets.only(bottom: 12),
      );
      expect(find.byType(ScheduleWishlistItemCard), findsOneWidget);
      await app.everyPlaceReacts('가고 싶은 곳');
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '일정 사진은 그림 위에 표시가 나고 한 번만 커진다',
    (tester, app) async {
      app.server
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
        ]
        ..photos = schedulePhotos(3);
      await app.open(
        home: const TripScheduleDetailScreen(
          tripId: profileTrip,
          scheduleId: 'visit-1',
        ),
        overrides: [placeRatingsViewModelProvider.overrideWith(_Unrated.new)],
      );
      await app.show(_within(SchedulePhotoGrid));
      await showPictures(tester);
      await app.reacts(_within(SchedulePhotoGrid), radius: 12);
      await app.tap(_within(SchedulePhotoGrid));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await app.back();
      await app.everyPlaceReacts('일정 상세');
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '경비에서 누르는 곳이 모두 반응한다',
    (tester, app) async {
      await app.open();
      await app.tab('경비');
      for (final name in ['정산 완료', '정산 전', '전체 (']) {
        final chip = find.textContaining(name).first;
        await app.reacts(
          button(chip),
          radius: 20,
          margin: const EdgeInsets.symmetric(vertical: 6),
        );
        await app.tap(chip);
        expect(_bold(tester, chip), isTrue, reason: name);
      }
      final card = find.byType(ExpenseItemCard).first;
      final body =
          find
              .descendant(of: card, matching: find.byType(GestureDetector))
              .first;
      await app.reacts(body, radius: 16);
      await app.press(tester.getTopLeft(body) + const Offset(24, 24));
      expect(app.openedPages, hasLength(1));
      await app.everyPlaceReacts('경비');
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '사진과 위시리스트에서 누르는 곳이 모두 반응한다',
    (tester, app) async {
      app.server.photos = schedulePhotos(3);
      await app.open();
      await app.tab('사진');
      await showPictures(tester);
      await app.everyPlaceReacts('사진');
      await app.press(tester.getCenter(find.byTooltip('사진 추가')));
      await app.everyPlaceReacts('사진 추가');
      await app.back();
      await app.tab('위시리스트');
      await app.everyPlaceReacts('위시리스트');
      await app.tap(find.text('녹차 과자'));
      await app.everyPlaceReacts('물건 상세');
      await app.back();
      await app.press(tester.getCenter(find.byTooltip('물건 추가')));
      await app.everyPlaceReacts('물건 추가');
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '알림은 누르면 반응하고 한 번 읽고 한 번 연다',
    (tester, app) async {
      final inbox = _Inbox();
      sl.registerSingleton<NotificationRepository>(inbox);
      addTearDown(() => sl.unregister<NotificationRepository>());
      final push = PushNotificationHelper(_NoPush(), null);
      sl.registerSingleton<PushNotificationHelper>(push);
      addTearDown(() async {
        await sl.unregister<PushNotificationHelper>();
        // 가짜 시간 안에서 만든 구독이라 여기서 기다리면 끝나지 않는다.
        unawaited(push.dispose());
      });
      await app.open(home: const NotificationScreen());
      final row = button(find.text('새 일정이 생겼어요'));
      await app.reacts(row, radius: 12);
      expect(inbox.read, isEmpty);
      await app.tap(row);
      expect(inbox.read, ['note']);
      expect(app.openedPages, ['/trips/$profileTrip']);
      await app.everyPlaceReacts('알림');
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '멤버를 누르면 두 버튼이 따로 반응하고 먼저 묻는다',
    (tester, app) async {
      await app.open(home: const MemberManagementScreen(tripId: profileTrip));
      for (final (icon, title) in [
        (Icons.swap_horiz, '여행장 넘기기'),
        (Icons.person_remove_outlined, '멤버 내보내기'),
      ]) {
        final member = button(find.byIcon(Icons.chevron_right).first);
        await app.reacts(member, radius: 20);
        await app.tap(member);
        expect(find.byType(BottomSheet), findsOneWidget);
        final control = button(find.byIcon(icon).first);
        await app.reacts(control);
        await app.tap(control);
        expect(find.byType(AlertDialog), findsOneWidget, reason: title);
        await app.back();
      }
      expect(app.server.writes, isEmpty);
      await app.everyPlaceReacts('멤버');
    },
    sizes: _sizes,
    scales: const [1.0],
  );

  touchTest(
    '프로필 사진 버튼과 여행 관리의 닫기',
    (tester, app) async {
      await app.open(
        home: Scaffold(
          body: SafeArea(
            child: Consumer(
              builder:
                  (context, ref, _) => Column(
                    children: [
                      const ProfileInfoCard(
                        profile: UserProfile(
                          id: profileViewer,
                          email: 'me@example.invalid',
                          name: '하늘',
                          createdAt: stamp,
                        ),
                        activeTripBadge: '여행 중',
                      ),
                      TextButton(
                        onPressed:
                            () => showWorkspaceSettingsDialog(
                              context,
                              ref,
                              _workspace,
                              true,
                            ),
                        child: const Text('여행 관리 열기'),
                      ),
                    ],
                  ),
            ),
          ),
        ),
        overrides: [
          globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
        ],
      );
      final camera = button(find.byIcon(Icons.camera_alt));
      await app.reacts(camera, radius: _closed);
      await app.tap(camera);
      expect(find.byType(BottomSheet), findsOneWidget);
      await app.back();
      await app.everyPlaceReacts('프로필');

      await app.tap(find.text('여행 관리 열기'));
      final close = button(find.byIcon(Icons.close).first);
      await app.reacts(close, radius: _closed);
      await app.everyPlaceReacts('여행 관리');
      await app.back();
      await app.tap(find.text('여행 관리 열기'));
      await app.tap(close);
      expect(find.byType(Dialog), findsNothing);
    },
    sizes: _sizes,
    scales: const [1.0],
  );
}

const _workspace = TripWorkspace(
  trip: Trip(
    id: profileTrip,
    title: '도쿄 여행',
    startDate: '2026-12-27',
    endDate: '2026-12-29',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(
      id: profileViewer,
      name: '하늘',
      role: 'owner',
      status: 'accepted',
    ),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);
