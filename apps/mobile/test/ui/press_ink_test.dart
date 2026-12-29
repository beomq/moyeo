import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

import 'press_fixture.dart';

void main() {
  testWidgets('카드 안의 버튼을 누르면 버튼만 반응하고 버튼만 한 번 눌린다', (tester) async {
    var card = 0;
    var button = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: AppCard(
            onTap: () => card++,
            child: Align(
              alignment: Alignment.centerLeft,
              child: PressInk(
                onTap: () => button++,
                margin: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Colors.indigo,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox.square(dimension: 60),
              ),
            ),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(PressInk).last);
    final circle = RRect.fromRectXY(box.deflate(10), 30, 30);
    final rest = await Frame.of(tester);
    // 둘레의 빈 곳을 눌러도 표시는 보이는 원 안에만 난다.
    for (final point in [box.center, box.topLeft + const Offset(2, 2)]) {
      final finger = await holdAt(tester, point);
      final changed = rest.changed(await Frame.of(tester));
      expect(changed, isNotEmpty);
      expect(changed.where((dot) => !circle.inflate(1).contains(dot)), isEmpty);
      await finger.up();
      await tester.pumpAndSettle();
    }
    expect((card, button), (0, 2));
    expect(rest.changed(await Frame.of(tester)), isEmpty);
  });

  testWidgets('넓게 놓인 칩은 어디를 눌러도 칩 안에만 표시가 나고 한 번 눌린다', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 60,
              child: AppChip(label: '전체 일정', onTap: () => pressed++),
            ),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(PressInk));
    final chip = RRect.fromRectAndRadius(box, const Radius.circular(999));
    final rest = await Frame.of(tester);
    final whole = tester.getRect(find.byType(AppChip));
    for (final point in [box.center, whole.topLeft + const Offset(2, 2)]) {
      final finger = await holdAt(tester, point);
      final changed = rest.changed(await Frame.of(tester));
      expect(changed.length / (box.width * box.height), greaterThan(.4));
      expect(changed.where((dot) => !chip.inflate(1).contains(dot)), isEmpty);
      await finger.up();
      await tester.pumpAndSettle();
    }
    expect(pressed, 2);
  });

  testWidgets('글을 쓰다 다음으로 가면 사이의 누르는 자리를 건너 입력칸으로 간다', (tester) async {
    final next = FocusNode();
    addTearDown(next.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: Column(
            children: [
              const TextField(textInputAction: TextInputAction.next),
              PressInk(onTap: () {}, child: const Text('분류')),
              TextField(focusNode: next),
            ],
          ),
        ),
      ),
    );
    await tester.showKeyboard(find.byType(TextField).first);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(next.hasPrimaryFocus, isTrue);
  });
}
