import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/schedule/screens/schedule_reorder_screen.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_detail_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_form_dialog.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../support/golden_fonts.dart';
import 'touch_size_fixture.dart';

final _yesterday = [visit(1, '09:30', '아침 식사', day: '2026-12-27')];

bool _bold(WidgetTester tester, Finder text) =>
    tester.widget<Text>(text).style!.fontWeight == FontWeight.bold;

void main() {
  setUpAll(loadGoldenFonts);

  touchTest('홈의 멤버 초대와 총무 설정, 두 창의 닫기', (tester, app) async {
    app.server.schedules = _yesterday;
    await app.open();
    final invite = button(find.text('멤버 초대'));
    await app.edges(invite, (side) async {
      expect(find.text('여행 메이트 초대'), findsOneWidget, reason: side);
      await app.back();
    });
    await app.closeEdges(() => app.tap(invite));

    await app.tap(find.text('공금 예산 현황 보기'));
    final treasurer = button(find.text('총무 설정'));
    await app.edges(treasurer, (side) async {
      expect(find.text('총무 변경'), findsOneWidget, reason: side);
      await app.back();
    });
    await app.closeEdges(() => app.tap(treasurer));
  });

  touchTest('홈의 전체보기는 일정 탭을 한 번 열고, 거기서 민 손은 화면을 움직인다', (tester, app) async {
    app.server
      ..now = tokyo(28, 10)
      ..schedules = _yesterday;
    await app.open();
    final all = button(find.text('전체보기'));
    await app.edges(all, (side) async {
      expect(find.byType(ScheduleDateSelector), findsOneWidget, reason: side);
      await app.tab('홈');
    });

    await app.show(all);
    final page =
        tester
            .state<NestedScrollViewState>(find.byType(NestedScrollView))
            .outerController;
    final from = (page.offset, tester.getRect(all));
    await tester.dragFrom(
      reach(tester.getRect(all)).bottomCenter - const Offset(0, 1),
      Offset(0, page.offset > 60 ? 90 : -90),
    );
    await tester.pumpAndSettle();
    expect((page.offset, tester.getRect(all)), isNot(from));
    expect(find.byType(ScheduleDateSelector), findsNothing);
  });

  touchTest('보기만 하는 멤버의 홈에는 초대가 없고 그 자리도 반응하지 않는다', (tester, app) async {
    app.server
      ..role = 'viewer'
      ..schedules = _yesterday;
    await app.open();
    final title = find.textContaining('여행 멤버 ', findRichText: true);
    await app.show(title);
    expect(find.text('멤버 초대'), findsNothing);
    final card = tester.getRect(
      find.ancestor(of: title, matching: find.byType(DecoratedBox)).first,
    );
    final y = tester.getCenter(title).dy;
    for (var x = card.right - 90; x < card.right; x += 22) {
      await app.press(Offset(x, y));
      expect(find.byType(Dialog), findsNothing);
    }
  }, sizes: const [Size(390, 844)]);

  touchTest('위시리스트의 분류와 구매, 물건 창의 닫기', (tester, app) async {
    await app.open();
    await app.tab('위시리스트');
    for (final name in ['선물', '화장품']) {
      final chip = find.text(name).first;
      await app.edges(button(chip), (side) async {
        expect(_bold(tester, chip), isTrue, reason: side);
        await app.tap(find.text('전체'));
        expect(_bold(tester, chip), isFalse);
      });
    }
    final gift = button(find.text('선물').first);
    await app.show(gift);
    final area = reach(tester.getRect(gift));
    await app.press(Offset(area.right + 4, area.center.dy));
    expect(_bold(tester, find.text('전체')), isTrue);

    final first = tester.getRect(gift);
    await tester.dragFrom(
      Offset(first.center.dx, area.top + 1),
      const Offset(-60, 0),
    );
    await tester.pumpAndSettle();
    if (app.size.width < 390) {
      expect(tester.getRect(gift).left, lessThan(first.left));
    }
    expect(_bold(tester, find.text('전체')), isTrue);

    final buy = button(find.text('구매하기'));
    await app.edges(buy, (side) async {
      expect(find.byType(ShoppingPurchaseDialog), findsOneWidget, reason: side);
      expect(find.byType(ShoppingDetailDialog), findsNothing, reason: side);
      await app.back();
    });
    await app.show(buy);
    final body = reach(tester.getRect(buy)).centerLeft - const Offset(13, 0);
    await app.closeEdges(() => app.press(body), window: ShoppingDetailDialog);
    await app.closeEdges(
      () => app.press(tester.getCenter(find.byIcon(Icons.add))),
      window: ShoppingFormDialog,
    );
    var undone = 0;
    await app.edges(button(find.text('구매취소')), (side) {
      expect(app.server.writes, hasLength(++undone), reason: side);
      expect(find.byType(Dialog), findsNothing, reason: side);
    });
  });

  touchTest('경비의 정산 거르기', (tester, app) async {
    await app.open();
    await app.tab('경비');
    final all = find.textContaining('전체 (');
    final waiting = find.textContaining('정산 전').first;
    final done = find.textContaining('정산 완료').first;
    await app.edges(button(waiting), (side) async {
      expect(_bold(tester, waiting), isTrue, reason: side);
      await app.tap(all);
      expect(_bold(tester, waiting), isFalse);
    });

    await app.edges(button(done), (side) async {
      expect(_bold(tester, done), isTrue, reason: side);
      await app.tap(waiting);
      expect(_bold(tester, waiting), isTrue);
    });
  });

  touchTest('사진 추가 창의 닫기', (tester, app) async {
    await app.open();
    await app.tab('사진');
    await app.closeEdges(
      () => app.press(tester.getCenter(find.byIcon(Icons.add_a_photo))),
    );
  });

  touchTest('일정의 날짜 미정·기간 밖과 등록 창의 닫기', (tester, app) async {
    app.server.schedules = [
      ...fiveVisits,
      visit(6, null, '언젠가 갈 곳', zone: null)..['local_start_date'] = null,
      visit(7, null, '전날 짐 싸기', day: '2026-12-20'),
    ];
    await app.open();
    await app.tab('일정');
    for (final name in ['날짜 미정', '기간 밖']) {
      final chip = find.descendant(
        of: find.byType(ScheduleDateSelector),
        matching: find.text(name),
      );
      bool chosen() => tester.widget<Text>(chip).style!.color == Colors.white;
      await app.edges(button(chip), (side) async {
        expect(chosen(), isTrue, reason: side);
        await app.tap(find.text('가고 싶은 곳').first);
        expect(chosen(), isFalse);
      });
    }
    await app.closeEdges(
      () => app.press(tester.getCenter(find.byTooltip('일정 등록'))),
    );
  });

  touchTest('찬성과 반대는 따로 눌리고 카드를 열거나 물들이지 않는다', (tester, app) async {
    app.server.schedules = [
      visit(
        1,
        null,
        '시부야 스카이 전망대에서 해 지는 것 보기',
        status: 'wishlist',
        place: 'cafe',
      ),
    ];
    await app.open();
    await app.tab('일정');
    await app.tap(find.text('가고 싶은 곳').first);
    final writes = app.server.writes;
    final yes = find.byIcon(Icons.thumb_up_alt_outlined);
    final no = find.byIcon(Icons.thumb_down_alt_outlined);
    var votes = 0;
    for (final vote in [yes, no]) {
      await app.edges(button(vote), (side) {
        expect(writes, hasLength(++votes), reason: side);
        expect(app.server.lastWrite, containsPair('vote', vote == yes));
        expect(app.server.lastWrite, containsPair('schedule_id', 'visit-1'));
        expect(app.openedPages, isEmpty, reason: side);
      });
    }

    final area = reach(tester.getRect(button(yes)));
    final title = find.textContaining('시부야 스카이');
    expect(tester.getRect(title).top - area.bottom, closeTo(6, .01));
    expect(tester.getRect(button(no)).left - area.right, closeTo(6, .01));
    await app.press(area.bottomCenter + const Offset(0, 3));
    expect(app.openedPages, hasLength(1));
    expect(writes, hasLength(votes));

    final card =
        find
            .descendant(
              of: find.byType(ScheduleWishlistItemCard),
              matching: find.byType(InkWell),
            )
            .first;
    Future<void> hold(Offset point, Matcher spreads) async {
      final touch = await tester.startGesture(point);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 100));
      final material = Material.of(tester.element(card)) as dynamic;
      final inks = material.debugInkFeatures as List<InkFeature>? ?? const [];
      expect(
        inks.where((ink) => ink.referenceBox.size == tester.getSize(card)),
        spreads,
        reason: '$point',
      );
      await touch.cancel();
      await tester.pumpAndSettle();
    }

    await hold(area.topCenter + const Offset(0, 1), isEmpty);
    await hold(tester.getCenter(title), isNotEmpty);
  });

  touchTest('순서 손잡이는 바로 끌리고 본문을 밀면 목록이 움직인다', (tester, app) async {
    app.server.schedules = [
      for (var i = 1; i <= 20; i++)
        visit(i, '${'${i + 2}'.padLeft(2, '0')}:00', '들를 곳 $i'),
    ];
    await app.open();
    await app.tab('일정');
    Navigator.of(tester.element(find.byType(ScheduleDateSelector))).push(
      MaterialPageRoute<void>(
        builder:
            (_) => const ScheduleReorderScreen(
              tripId: profileTrip,
              tripStartDate: '2026-12-27',
              tripEndDate: '2026-12-29',
            ),
      ),
    );
    await tester.pumpAndSettle();
    final writes = app.server.writes;
    final handle = find.byIcon(Icons.drag_handle).at(1);
    Rect area() {
      final box = tester.getRect(handle);
      // 지금 손잡이는 그림 왼쪽 8까지 한 칸이다.
      return reach(Rect.fromLTRB(box.left - 8, box.top, box.right, box.bottom));
    }

    Future<void> drag(Offset from) async {
      final touch = await tester.startGesture(from);
      for (var step = 0; step < 8; step++) {
        await touch.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await touch.up();
      await tester.pumpAndSettle();
    }

    var moved = 0;
    for (final from in [
      area().centerLeft + const Offset(1, 0),
      area().centerRight - const Offset(1, 0),
      area().topCenter + const Offset(0, 1),
      area().bottomCenter - const Offset(0, 1),
    ]) {
      await drag(from);
      expect(writes, hasLength(++moved), reason: '$from');
    }

    final list = tester.state<ScrollableState>(find.byType(Scrollable).last);
    final start = list.position.pixels;
    await tester.dragFrom(
      Offset(area().left - 30, area().center.dy),
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    expect(list.position.pixels, greaterThan(start));
    expect(writes, hasLength(moved));
  });
}
