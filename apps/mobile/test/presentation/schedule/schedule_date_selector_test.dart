import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';

import '../../support/golden_fonts.dart';

final _days = getTripDays('2026-09-01', '2026-09-14');
final _strip = find.byType(SingleChildScrollView);

Finder _chip(String label) =>
    find
        .ancestor(of: find.text(label), matching: find.byType(GestureDetector))
        .first;

void _expectWhole(WidgetTester tester, String label) {
  final row = tester.getRect(_strip);
  final chip = tester.getRect(_chip(label));
  expect(chip.left, greaterThanOrEqualTo(row.left));
  expect(chip.right, lessThanOrEqualTo(row.right));
  expect(_chip(label).hitTestable(), findsOneWidget);
}

Future<void> _show(
  WidgetTester tester,
  String selected, {
  ValueChanged<String>? onSelect,
  int length = 14,
  bool extra = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: WorkspaceContent(
          child: ScheduleDateSelector(
            days: _days.take(length).toList(),
            selectedDate: selected,
            showOutside: extra,
            showUndated: extra,
            onSelect: onSelect ?? (_) {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(loadGoldenFonts);
  for (final (width, right) in [(390.0, 0.0), (466.0, 84.0)]) {
    group('날짜 줄 너비 $width', () {
      void size(WidgetTester tester) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 678);
        tester.view.padding = FakeViewPadding(right: right);
        tester.view.viewPadding = FakeViewPadding(right: right);
        addTearDown(tester.view.reset);
      }

      testWidgets('14일 여행에서 오늘인 12일이 처음부터 온전히 보인다', (tester) async {
        size(tester);
        await _show(tester, '2026-09-12');
        expect(tester.getRect(_strip).right, lessThanOrEqualTo(width - right));
        _expectWhole(tester, '12');
        final first = tester.getRect(_chip('12'));
        await tester.pumpAndSettle();
        expect(tester.getRect(_chip('12')), first);
      });

      testWidgets('누른 날이 반영되고 새로 그려져도 줄을 옮기지 않는다', (tester) async {
        size(tester);
        String selected = '2026-09-01';
        await _show(tester, selected, onSelect: (day) => selected = day);
        await tester.drag(_strip, const Offset(-260, 0));
        await tester.pumpAndSettle();
        final row = tester.getRect(_strip);
        final chip = _days.map((day) => _chip(day.day.toString())).lastWhere((
          finder,
        ) {
          final box = tester.getRect(finder);
          return box.left >= row.left && box.right <= row.right;
        });
        final before = tester.getRect(chip);
        await tester.tap(chip);
        expect(selected, isNot('2026-09-01'));
        await _show(tester, selected);
        await _show(tester, selected);
        await tester.pumpAndSettle();
        expect(tester.getRect(chip), before);
      });
    });
  }

  testWidgets('기간 단축으로 자동 선택된 첫날이 보인다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await _show(tester, '2026-09-14');
    await tester.drag(_strip, const Offset(-800, 0));
    await tester.pumpAndSettle();
    await _show(tester, '2026-09-01', length: 10, extra: true);
    _expectWhole(tester, '1');
  });

  for (final (key, label) in [
    (outsideScheduleDateKey, '기간 밖'),
    (undatedScheduleDateKey, '날짜 미정'),
    ('wishlist', '가고 싶은 곳'),
  ]) {
    testWidgets('자동으로 바뀐 $label 칸이 보인다', (tester) async {
      await _show(tester, '2026-09-14', extra: true);
      await tester.drag(_strip, const Offset(-800, 0));
      await tester.pumpAndSettle();
      await _show(tester, key, extra: true);
      _expectWhole(tester, label);
    });
  }

  testWidgets('손으로 옮겨 둔 줄은 선택이 그대로면 다시 그려도 유지된다', (tester) async {
    await _show(tester, '2026-09-01', extra: true);
    await tester.drag(_strip, const Offset(-400, 0));
    await tester.pumpAndSettle();
    final moved = tester.getRect(_chip('1'));
    expect(moved.left, lessThan(tester.getRect(_strip).left));
    await _show(tester, '2026-09-01', extra: true);
    await tester.pumpAndSettle();
    expect(tester.getRect(_chip('1')), moved);
  });

  testWidgets('손을 대고 있는 동안 다른 날로 자동 선택돼도 줄을 당기지 않는다', (tester) async {
    await _show(tester, '2026-09-01', extra: true);
    final touch = await tester.startGesture(tester.getCenter(_strip));
    final before = tester.getRect(_chip('1'));
    await _show(tester, '2026-09-14', extra: true);
    await tester.pump();
    expect(tester.getRect(_chip('1')), before);
    await touch.cancel();
  });
}
