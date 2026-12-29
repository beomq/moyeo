import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/schedule/widgets/add_schedule_dialog.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';

import '../tool/profile_support/fixture.dart';
import 'presentation/dashboard/home_phase_fixture.dart';
import 'presentation/global_trip/fake_global_trip_gateway.dart';
import 'support/golden_fonts.dart';
import 'ui/touch_size_fixture.dart';

void main() {
  setUpAll(loadGoldenFonts);
  final add = find.byTooltip('일정 추가');
  final reorder = find.byKey(const Key('schedule-reorder'));
  final toggle = find.byKey(const Key('schedule-view-toggle'));
  final cards = find.byType(ScheduleTimelineItemCard);

  for (final role in ['owner', 'editor']) {
    touchTest(
      '머리글을 접어도 여행 관리에서 제목을 편집한다 · $role',
      (tester, app) async {
        app.server.role = role;
        await app.open(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(
              FakeGlobalTripGateway(),
            ),
          ],
        );
        await app.tab('일정');
        final list =
            find
                .ancestor(of: cards.first, matching: find.byType(ListView))
                .first;
        await tester.fling(list, const Offset(0, -1200), 2400);
        await tester.pumpAndSettle();
        final outer =
            tester
                .state<NestedScrollViewState>(find.byType(NestedScrollView))
                .outerController
                .position;
        expect(outer.pixels, greaterThan(0));
        expect(outer.pixels, outer.maxScrollExtent);
        final manage = find.descendant(
          of: find.byType(WorkspaceSliverHeader),
          matching: find.byTooltip('여행 관리'),
        );
        expect(tester.getSize(manage).shortestSide, greaterThanOrEqualTo(44));
        await tester.tap(manage);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(Dialog, '여행 제목 *'), findsOneWidget);
        await app.back();
      },
      sizes: const [Size(320, 568), Size(390, 844), duo, Size(669, 951)],
      scales: const [1.2],
    );
  }

  touchTest(
    '편집자가 열람자가 되면 이전 관리 동작도 창을 열 수 없다',
    (tester, app) async {
      app.server.role = 'editor';
      await app.open(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
        ],
      );
      await app.tab('일정');
      final manage = find.byTooltip('여행 관리');
      final open =
          tester
              .widget<TextButton>(
                find.descendant(
                  of: manage,
                  matching: find.bySubtype<TextButton>(),
                ),
              )
              .onPressed!;
      expect(add, findsOneWidget);
      expect(reorder, findsOneWidget);
      expect(find.text('내 참여 날짜'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(add),
        listen: false,
      );
      app.server.role = 'viewer';
      await container
          .read(currentUserTripWorkspaceProvider(profileTrip).notifier)
          .refreshSections({WorkspaceSection.members});
      await tester.pumpAndSettle();
      expect(manage, findsNothing);
      expect(add, findsNothing);
      expect(reorder, findsNothing);
      expect(find.text('내 참여 날짜'), findsOneWidget);
      open();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    },
    sizes: const [duo],
    scales: const [1.2],
  );

  for (final dark in [false, true]) {
    touchTest(
      '목록 끝에서도 일정 추가가 마지막 방문과 겹치지 않는다 · dark=$dark',
      (tester, app) async {
        app.dark = dark;
        await app.open();
        await app.tab('일정');
        expect(find.byTooltip('여행 관리'), findsOneWidget);
        expect(find.byKey(const Key('schedule-trip-management')), findsNothing);
        final row = tester.getRect(add);
        final right = app.size.width - tester.view.padding.right;
        expect(row.left, greaterThanOrEqualTo(0));
        expect(row.right, lessThanOrEqualTo(right));
        expect(row.width, greaterThanOrEqualTo(right - 40));
        expect(row.height, greaterThanOrEqualTo(44));
        expect(
          row.bottom,
          lessThanOrEqualTo(app.size.height - tester.view.padding.bottom),
        );
        expect(
          row.bottom,
          greaterThan(app.size.height - tester.view.padding.bottom - 24),
        );
        expect(
          tester.getRect(toggle).right,
          lessThanOrEqualTo(tester.getRect(reorder).left),
        );
        expect(
          tester.getCenter(reorder).dy,
          closeTo(tester.getCenter(toggle).dy, 1),
        );
        expect(tester.getSize(reorder).shortestSide, greaterThanOrEqualTo(44));
        final list =
            find
                .ancestor(of: cards.first, matching: find.byType(ListView))
                .first;
        await tester.fling(list, const Offset(0, -1200), 2400);
        await tester.pumpAndSettle();
        final last = find.ancestor(of: find.text('저녁 이자카야'), matching: cards);
        final end = tester.getRect(last);
        expect(end.top, greaterThanOrEqualTo(tester.getRect(list).top));
        expect(end.bottom, lessThanOrEqualTo(row.top));
        expect(tester.getRect(add), row);
        await app.tab('홈');
        expect(add, findsNothing);
        await app.tab('일정');
        expect(tester.getRect(last), end);
        ScaffoldMessenger.of(
          tester.element(add),
        ).showSnackBar(const SnackBar(content: Text('저장했습니다')));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(SnackBar)).bottom,
          lessThanOrEqualTo(row.top),
        );
      },
      sizes: const [Size(320, 568), Size(390, 844), duo, Size(669, 951)],
    );
  }

  touchTest(
    '빈 날과 방문 하나, 특별한 날짜와 도시별에서도 한 곳에서만 추가한다',
    (tester, app) async {
      app.server.schedules = [
        visit(1, '09:30', '아침 식사'),
        visit(2, null, '언젠가 갈 곳', zone: null)..['local_start_date'] = null,
        visit(3, null, '짐 싸기', day: '2026-12-20'),
      ];
      await app.open();
      await app.tab('일정');
      expect(cards, findsOneWidget);
      for (final (label, day) in [
        ('29', '2026-12-29'),
        ('가고 싶은 곳', 'wishlist'),
        ('날짜 미정', 'undated'),
        ('기간 밖', '2026-12-27'),
        ('28', '2026-12-28'),
        ('도시별', '2026-12-28'),
      ]) {
        if (label == '도시별') {
          await app.press(tester.getCenter(find.text(label)));
        } else {
          await app.tap(
            find.descendant(
              of: find.byType(ScheduleDateSelector),
              matching: find.text(label),
            ),
          );
        }
        if (label == '29') expect(find.text('등록된 일정이 없습니다'), findsOneWidget);
        expect(find.text('일정 추가'), findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        final rect = tester.getRect(add);
        for (final point in [
          rect.centerLeft + const Offset(1, 0),
          rect.centerRight - const Offset(1, 0),
          rect.topCenter + const Offset(0, 1),
          rect.bottomCenter - const Offset(0, 1),
        ]) {
          await tester.tapAt(point);
          await tester.tapAt(point);
          await tester.pumpAndSettle();
          final dialog = find.byType(AddScheduleDialog, skipOffstage: false);
          expect(tester.widget<AddScheduleDialog>(dialog).initialDay, day);
          await app.back();
          expect(dialog, findsNothing);
        }
      }
      await app.press(tester.getCenter(add));
      final title =
          find
              .descendant(
                of: find.byType(AddScheduleDialog),
                matching: find.byType(TextField),
              )
              .first;
      await tester.enterText(title, '기차역');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getRect(title).bottom, lessThanOrEqualTo(duo.height - 300));
      expect(find.text('기차역'), findsOneWidget);
      await app.back();
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(add.hitTestable(), findsOneWidget);
    },
    sizes: const [duo],
    scales: const [1.2],
  );

  touchTest(
    '열람자는 날짜별과 도시별 모두 내 참여 날짜만 관리한다',
    (tester, app) async {
      app.server.role = 'viewer';
      await app.open();
      await app.tab('일정');
      for (final label in ['날짜별', '도시별']) {
        await app.press(tester.getCenter(find.text(label)));
        expect(add, findsNothing);
        expect(find.text('일정 추가'), findsNothing);
        expect(reorder, findsNothing);
        final personal = find.byKey(const Key('schedule-personal-dates'));
        expect(find.text('내 참여 날짜'), findsOneWidget);
        expect(
          tester.getCenter(personal).dy,
          closeTo(tester.getCenter(toggle).dy, 1),
        );
        expect(tester.getSize(personal).shortestSide, greaterThanOrEqualTo(44));
        await app.press(tester.getCenter(personal));
        expect(app.openedPages.last, endsWith('/attendance'));
      }
    },
    sizes: const [Size(320, 568), Size(390, 844), duo, Size(669, 951)],
    scales: const [1.2],
  );
}
