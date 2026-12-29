import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';

void main() {
  testWidgets('여백에 닿은 손은 가까운 버튼 하나만 받고 이웃의 손은 뺏지 않는다', (tester) async {
    final pressed = <String>[];
    Widget box(String name, double left, {bool target = true}) {
      final box = GestureDetector(
        onTap: () => pressed.add(name),
        child: const ColoredBox(
          color: Colors.black,
          child: SizedBox.square(dimension: 20),
        ),
      );
      return Positioned(
        left: left,
        top: 40,
        child: target ? TouchTarget(child: box) : box,
      );
    }

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 100,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => pressed.add('카드'),
              child: TouchArea(
                child: Stack(
                  children: [
                    box('첫째', 2),
                    box('둘째', 40),
                    box('이웃', 72, target: false),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    for (final (x, y, expected) in [
      (12.0, 50.0, '첫째'),
      (12.0, 29.0, '첫째'),
      (12.0, 27.0, '카드'),
      (1.0, 50.0, '첫째'),
      (43.0, 30.0, '둘째'),
      (30.0, 50.0, '첫째'),
      (32.0, 50.0, '둘째'),
      (65.0, 50.0, '둘째'),
      (71.0, 50.0, '둘째'),
      (73.0, 50.0, '이웃'),
      (73.0, 65.0, '카드'),
      (150.0, 50.0, '카드'),
    ]) {
      await tester.tapAt(Offset(x, y));
      expect(pressed, [expected], reason: '($x, $y)');
      pressed.clear();
    }
  });

  /// 위로 40을 비운 칸 안의 목록. 첫 줄은 높이 20인 버튼이다.
  Future<(List<String>, ScrollController)> pumpList(
    WidgetTester tester, {
    Widget Function(Widget button) wrap = _asIs,
  }) async {
    final pressed = <String>[];
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 140,
            child: TouchArea(
              padding: const EdgeInsets.only(top: 40),
              child: ListView(
                controller: scroll,
                children: [
                  wrap(
                    TouchTarget(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => pressed.add('버튼'),
                        child: const SizedBox(height: 20),
                      ),
                    ),
                  ),
                  const SizedBox(height: 400),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return (pressed, scroll);
  }

  testWidgets('목록 둘레에서 시작한 스크롤도 목록에 닿고, 밀려 나간 버튼은 눌리지 않는다', (tester) async {
    final (pressed, scroll) = await pumpList(tester);
    await tester.tapAt(const Offset(150, 30));
    expect(pressed, ['버튼']);

    await tester.dragFrom(const Offset(150, 30), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(30));
    scroll.jumpTo(30);
    await tester.pump();
    for (final y in [12.0, 20.0, 35.0]) {
      await tester.tapAt(Offset(150, y));
    }
    expect(pressed, ['버튼']);
  });

  for (final (name, wrap) in [
    ('AbsorbPointer', (Widget button) => AbsorbPointer(child: button)),
    ('IgnorePointer', (Widget button) => IgnorePointer(child: button)),
  ]) {
    testWidgets('$name로 막힌 버튼은 둘레에서도 눌리지 않는다', (tester) async {
      final (pressed, _) = await pumpList(tester, wrap: wrap);
      for (final y in [30.0, 50.0, 65.0]) {
        await tester.tapAt(Offset(150, y));
      }
      expect(pressed, isEmpty);
    });
  }
}

Widget _asIs(Widget button) => button;
