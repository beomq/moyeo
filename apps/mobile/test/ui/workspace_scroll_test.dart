import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../support/golden_fonts.dart';
import 'add_rows_fixture.dart';
import 'press_fixture.dart' show showPictures;

const _iPhone17 = Size(402, 874);
const _tabs = ['홈', '일정', '경비', '사진', '위시리스트'];

/// 손가락을 한 번에 옮기는 거리.
const _step = 4.0;

class _Page {
  _Page(this.t, this.size, this.server);

  final WidgetTester t;
  final Size size;
  final AddRowsServer server;

  NestedScrollViewState get _nested =>
      t.state<NestedScrollViewState>(find.byType(NestedScrollView));
  ScrollPosition get outer => _nested.outerController.position;
  ScrollPosition? get inner => _nested.innerController.positions.firstOrNull;
  double get headerBottom => t.getRect(find.byType(WorkspaceTabBar)).bottom;

  double get collapsedTitleOpacity {
    final title = find.descendant(
      of: find.byType(WorkspaceSliverHeader),
      matching: find.text('도쿄와 요코하마 겨울 여행'),
    );
    return t
        .widgetList<Opacity>(
          find.ancestor(of: title.last, matching: find.byType(Opacity)),
        )
        .first
        .opacity;
  }

  Future<void> tab(String name) async {
    await t.tap(
      find.descendant(
        of: find.byType(WorkspaceTabBar),
        matching: find.text(name),
      ),
    );
    if (name == '사진') {
      await t.pump();
      await showPictures(t);
    }
    await t.pumpAndSettle();
  }

  /// 목록 안에서 온전히 보이는 글과 그림 가운데, 손가락이 갈 쪽에서 가장 먼 것.
  /// 목록 위에 고정된 줄은 헤더와만 움직이므로 재지 않는다.
  RenderBox line({bool up = true}) {
    final list = inner!.context.storageContext;
    final (low, high) = (
      top(list.findRenderObject()! as RenderBox),
      size.height * .8,
    );
    final seen =
        find
            .descendant(
              of: find.byElementPredicate((element) => element == list),
              matching: find.byWidgetPredicate(
                (widget) => widget is RichText || widget is RawImage,
              ),
            )
            .evaluate()
            .map((element) => element.renderObject! as RenderBox)
            .where((box) => top(box) >= low && _bottom(box) < high)
            .toList()
          ..sort((a, b) => top(a).compareTo(top(b)));
    return up ? seen.last : seen.first;
  }

  static double _bottom(RenderBox box) => top(box) + box.size.height;

  static double top(RenderBox box) => box.localToGlobal(Offset.zero).dy;

  /// 손가락을 [distance]만큼 [_step]씩 옮기며, 같은 만큼 움직이지 않은 자리를
  /// 모은다. 끌기로 인정받기 전의 첫 움직임은 재지 않는다.
  Future<List<String>> drag(double distance) async {
    final finger = await t.startGesture(size.center(Offset.zero));
    final sign = distance.sign;
    await finger.moveBy(Offset(0, sign * (kTouchSlop + 1)));
    await t.pump();
    final watched = line(up: sign < 0);
    final stuck = <String>[];
    for (var moved = _step; moved <= distance.abs(); moved += _step) {
      final before = top(watched);
      await finger.moveBy(Offset(0, sign * _step));
      await t.pump();
      final went = top(watched) - before;
      if ((went - sign * _step).abs() > .01) {
        stuck.add('$moved에서 ${went.toStringAsFixed(1)}');
      }
    }
    await finger.up();
    await t.pumpAndSettle();
    return stuck;
  }

  /// 손가락이 초당 [speed]로 60pt를 지나 떨어진 것처럼 튕긴다. 화면이 받는
  /// 간격대로 보내야 약한 튕김도 튕김으로 인정된다.
  Future<void> fling(double direction, double speed) async {
    const every = Duration(milliseconds: 8);
    final step = Offset(0, direction * speed * every.inMilliseconds / 1000);
    final finger = await t.startGesture(size.center(Offset.zero));
    var at = Duration.zero;
    for (var moved = 0.0; moved < 60; moved += step.distance) {
      at += every;
      await finger.moveBy(step, timeStamp: at);
      await t.pump(every);
    }
    await finger.up(timeStamp: at);
  }

  /// 끝까지 접었을 때 헤더의 아래 끝.
  Future<double> collapse() async {
    outer.jumpTo(outer.maxScrollExtent);
    await t.pumpAndSettle();
    return headerBottom;
  }

  Future<void> expand() async {
    outer.jumpTo(0);
    await t.pumpAndSettle();
  }
}

void _scrollTest(
  String name,
  Future<void> Function(WidgetTester, _Page) body, {
  bool empty = false,
  List<double> scales = const [1.0, 1.2],
}) {
  for (final size in const [_iPhone17, duo]) {
    for (final scale in scales) {
      rowTest('$name · 폭 ${size.width.toInt()} 글자 $scale', (t, server) async {
        server.empty = empty;
        await server.open(t, size, scale, false);
        if (size == _iPhone17) {
          t.view.padding = const FakeViewPadding(top: 62, bottom: 34);
          t.view.viewPadding = t.view.padding;
          await t.pumpAndSettle();
        }
        await body(t, _Page(t, size, server));
      });
    }
  }
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final tab in _tabs) {
    _scrollTest('$tab: 접을 때도 펼 때도 본문은 손가락을 따라온다', (t, page) async {
      await page.tab(tab);
      await page.collapse();
      final range = page.outer.maxScrollExtent + page.inner!.maxScrollExtent;
      await page.expand();
      // 끝에서 튕기는 구간은 손가락보다 덜 움직이는 것이 맞다.
      final distance = min(320.0, range - 2 * kTouchSlop);

      expect(await page.drag(-distance), isEmpty, reason: '위로');
      expect(
        await page.drag(distance - 2 * kTouchSlop),
        isEmpty,
        reason: '아래로',
      );
    });
  }

  _scrollTest('헤더가 다 접히면 접힌 제목이 온전히 보인다', (t, page) async {
    final expanded = page.headerBottom;
    final collapsed = await page.collapse();

    expect(page.outer.maxScrollExtent, closeTo(expanded - collapsed, .01));
    expect(page.collapsedTitleOpacity, 1);
  });

  for (final tab in ['일정', '경비', '위시리스트']) {
    _scrollTest('$tab: 튕기면 멈췄다 다시 가지 않는다', (t, page) async {
      await page.tab(tab);
      for (final direction in [-1.0, 1.0]) {
        final inner = page.inner!;
        if (direction > 0) inner.jumpTo(250);
        final list = inner.context.storageContext.findRenderObject()!;
        double top() => _Page.top(list as RenderBox) - inner.pixels;
        await t.flingFrom(
          page.size.center(Offset.zero),
          Offset(0, direction * 60),
          1500,
        );
        final moves = <double>[];
        for (var last = top(); t.binding.hasScheduledFrame;) {
          await t.pump(const Duration(milliseconds: 16));
          moves.add(top() - last);
          last = top();
        }
        while (moves.isNotEmpty && moves.last.abs() < .01) {
          moves.removeLast();
        }
        // 첫 프레임은 튕김의 시작 시각만 정한다.
        expect(
          moves.skip(1).where((move) => move.abs() < .01),
          isEmpty,
          reason: '${direction < 0 ? '위로' : '아래로'} $moves',
        );
        expect(
          page.outer.pixels,
          direction < 0 ? page.outer.maxScrollExtent : 0,
        );
      }
    }, scales: const [1]);
  }

  for (final speed in [300.0, 450.0, 600.0]) {
    _scrollTest('초속 ${speed.toInt()}으로 튕기면 느려지기만 한다', (t, page) async {
      await page.tab('경비');
      for (final direction in [-1.0, 1.0]) {
        final inner = page.inner!;
        // 내릴 때는 목록에서 헤더로 넘어가는 자리를 지난다.
        if (direction > 0) inner.jumpTo(80);
        final list = inner.context.storageContext.findRenderObject()!;
        double top() => _Page.top(list as RenderBox) - inner.pixels;
        await page.fling(direction, speed);
        final speeds = <double>[];
        // 첫 프레임은 튕김의 시작 시각만 정한다.
        await t.pump(const Duration(milliseconds: 16));
        for (var last = top(); t.binding.hasScheduledFrame;) {
          await t.pump(const Duration(milliseconds: 16));
          speeds.add((top() - last) * direction);
          last = top();
          // 맨 위에 닿은 뒤의 튕김은 재지 않는다.
          if (direction > 0 && page.outer.pixels == 0) break;
        }
        await t.pumpAndSettle();
        expect(speeds.length, greaterThan(10));
        final jumps = [
          for (var i = 1; i < speeds.length; i++)
            if (speeds[i] > speeds[i - 1] + .1)
              '${speeds[i - 1].toStringAsFixed(1)}→${speeds[i].toStringAsFixed(1)}',
        ];
        expect(jumps, isEmpty, reason: direction < 0 ? '위로' : '아래로');
        page.inner!.jumpTo(0);
        page.outer.jumpTo(page.outer.maxScrollExtent);
        await t.pumpAndSettle();
      }
    }, scales: const [1]);
  }

  _scrollTest('목록이 튕기는 중에도 헤더의 탭은 한 번에 눌린다', (t, page) async {
    await page.tab('경비');
    page.outer.jumpTo(page.outer.maxScrollExtent);
    page.inner!.jumpTo(1000);
    await t.pumpAndSettle();
    await page.fling(1, 1500);
    await t.pump(const Duration(milliseconds: 16));
    await t.pump(const Duration(seconds: 1));
    final at = page.inner!.pixels;
    await t.pump(const Duration(milliseconds: 16));
    expect(page.inner!.pixels, lessThan(at), reason: '아직 움직인다');
    // 움직이는 목록을 멈추려는 누름이 카드를 열면 안 된다.
    expect(find.byType(ExpenseItemCard).hitTestable(), findsNothing);

    final stopped = page.inner!.pixels;
    await page.tab('사진');
    expect(
      t.widget<WorkspaceTabBar>(find.byType(WorkspaceTabBar)).selectedIndex,
      3,
    );
    await page.tab('경비');
    expect(page.inner!.pixels, stopped);
  }, scales: const [1]);

  _scrollTest('목록이 튕기는 중에도 날짜와 순서 변경이 한 번에 눌린다', (t, page) async {
    await page.tab('일정');
    for (final press in ['27', '순서 변경']) {
      page.outer.jumpTo(page.outer.maxScrollExtent);
      page.inner!.jumpTo(page.inner!.maxScrollExtent);
      await t.pumpAndSettle();
      await page.fling(1, 300);
      await t.pump(const Duration(milliseconds: 16));
      await t.pump(const Duration(milliseconds: 400));
      final at = page.inner!.pixels;
      await t.pump(const Duration(milliseconds: 16));
      expect(page.inner!.pixels, lessThan(at), reason: '아직 움직인다');
      expect(find.text(press).hitTestable(), findsOneWidget, reason: press);
      await t.tap(find.text(press));
      await t.pumpAndSettle();
      if (press == '27') {
        expect(find.text('우에노 공원'), findsNothing, reason: '27일로 바뀐다');
        await t.tap(find.text('28'));
        await t.pumpAndSettle();
      } else {
        expect(
          page.server.router.routes.single,
          startsWith('/trips/$profileTrip/schedule/reorder'),
        );
        page.server.router.pending!.complete();
        await t.pumpAndSettle();
      }
    }
  }, scales: const [1]);

  _scrollTest('내용이 짧으면 접힌 자리에서 바로 다시 펴진다', (t, page) async {
    for (final tab in _tabs) {
      await page.tab(tab);
      final expanded = page.headerBottom;
      final collapsed = await page.collapse();
      expect(page.outer.maxScrollExtent, closeTo(expanded - collapsed, .01));

      final finger = await t.startGesture(page.size.center(Offset.zero));
      await finger.moveBy(const Offset(0, kTouchSlop + 1));
      await t.pump();
      final before = page.headerBottom;
      await finger.moveBy(const Offset(0, _step));
      await t.pump();
      expect(page.headerBottom - before, closeTo(_step, .01), reason: tab);
      await finger.up();
      await page.expand();
    }
  }, empty: true);

  _scrollTest('탭을 다녀와도 보던 자리에서 이어서 움직인다', (t, page) async {
    await page.tab('일정');
    await page.drag(-page.outer.maxScrollExtent - 80);
    final line = page.line();
    final (at, offset) = (_Page.top(line), page.inner!.pixels);
    expect(offset, greaterThan(0));

    await page.tab('홈');
    await page.tab('일정');
    expect((_Page.top(line), page.inner!.pixels), (at, offset));

    // 다른 탭에서 헤더를 펴고 와도 목록의 자리는 그대로다.
    await page.tab('홈');
    await page.expand();
    await page.tab('일정');
    expect(page.inner!.pixels, offset);
    expect(await page.drag(-page.outer.maxScrollExtent - 40), isEmpty);
  });

  _scrollTest('헤더 바로 아래 줄을 보이게 해도 접힌 헤더가 펴지지 않는다', (t, page) async {
    await page.tab('일정');
    await page.drag(-page.outer.maxScrollExtent - 80);
    final at = (page.outer.pixels, page.inner!.pixels);

    page.line(up: false).showOnScreen();
    await t.pumpAndSettle();
    expect((page.outer.pixels, page.inner!.pixels), at);
  });

  _scrollTest('접힌 헤더의 버튼으로 초점이 가도 목록은 제자리다', (t, page) async {
    await page.tab('일정');
    await page.drag(-page.outer.maxScrollExtent - 80);
    final at = (page.outer.pixels, page.inner!.pixels);
    bool inHeader() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<WorkspaceSliverHeader>() !=
        null;

    // 뒤로가기, 멤버 권한 관리, 여행 관리를 차례로 지난 뒤 거꾸로 돌아온다.
    for (final back in [false, true]) {
      if (back) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      for (var i = 0; i < (back ? 2 : 3); i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
        expect(inHeader(), isTrue);
        expect((page.outer.pixels, page.inner!.pixels), at);
      }
      if (back) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
  });

  rowTest('접히는 길이가 소수점 오차만큼 달라져도 접힌 채로 있다', (t, server) async {
    await server.open(t, duo, 1, false);
    final page = _Page(t, duo, server);
    await page.tab('일정');
    final height = page.headerBottom - page.outer.maxScrollExtent;
    Future<void> inset(double top) async {
      t.view.padding = FakeViewPadding(top: top, right: 84, bottom: 34);
      t.view.viewPadding = t.view.padding;
      await t.pump();
    }

    page.outer.jumpTo(page.outer.maxScrollExtent);
    await t.pumpAndSettle();
    final range = page.outer.pixels;
    // 이 위 여백에서는 (여백+220)-(여백+106.5)가 113.5와 끝자리만 다르다.
    for (final top in [.3, .7, .8, 1.2]) {
      await inset(top);
      await inset(0);
      expect(t.takeException(), isNull, reason: '$top');
      expect(page.outer.pixels, range);
      expect(page.headerBottom, closeTo(height, .01));
    }
  });

  for (final scale in [1.0, 1.2]) {
    rowTest('펴고 접어도 헤더가 접힌 정도를 지킨다 · 글자 $scale', (t, server) async {
      await server.open(t, duo, scale, false);
      final page = _Page(t, duo, server);
      await page.tab('일정');
      Future<void> resize(double width) async {
        t.view.physicalSize = Size(width, duo.height);
        // 접었을 때만 오른쪽을 비운다.
        t.view.padding = FakeViewPadding(
          right: width == duo.width ? 84 : 0,
          bottom: 34,
        );
        t.view.viewPadding = t.view.padding;
        await t.pump();
      }

      // 다 펼친 상태와 접다 만 상태는 위치를 그대로 둔다.
      for (final offset in [0.0, 50.0]) {
        page.outer.jumpTo(offset);
        await t.pumpAndSettle();
        for (final width in [669.0, 466.0]) {
          await resize(width);
          expect(page.outer.pixels, offset);
        }
      }

      page.outer.jumpTo(page.outer.maxScrollExtent);
      await t.pumpAndSettle();
      page.inner!.jumpTo(80);
      await t.pumpAndSettle();
      final narrow = page.outer.maxScrollExtent;
      final height = page.headerBottom;
      for (final width in [669.0, 466.0]) {
        await resize(width);
        final wide = width > 600;
        expect(page.outer.maxScrollExtent, wide ? greaterThan(narrow) : narrow);
        expect(page.outer.pixels, page.outer.maxScrollExtent);
        expect(page.headerBottom, height, reason: '첫 프레임부터 접혀 있다');
        expect(page.collapsedTitleOpacity, 1);
        expect(page.inner!.pixels, 80);
        await t.pumpAndSettle();
        expect(page.outer.pixels, page.outer.maxScrollExtent);
      }
    });
  }
}
