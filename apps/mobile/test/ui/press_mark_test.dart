import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/press_mark.dart';

import 'press_fixture.dart';

void _tap() {}

Widget _styled(ButtonStyle Function(BuildContext context) style) => Builder(
  builder:
      (context) => FilledButton(
        onPressed: _tap,
        style: style(context),
        child: const Text('버튼'),
      ),
);

Widget _bar(IconButton back, IconButton action) =>
    AppBar(leading: back, actions: [action]);

/// Flutter의 버튼과, 진한 바탕의 표시를 써야 하는지.
final _buttons = <String, (Widget, bool)>{
  '글자': (const TextButton(onPressed: _tap, child: Text('버튼')), false),
  '아이콘': (const IconButton(onPressed: _tap, icon: Icon(Icons.add)), false),
  '채운': (const FilledButton(onPressed: _tap, child: Text('버튼')), true),
  '떠오른': (const ElevatedButton(onPressed: _tap, child: Text('버튼')), true),
  '테두리': (const OutlinedButton(onPressed: _tap, child: Text('버튼')), false),
  '빨간': (
    _styled(
      (context) => FilledButton.styleFrom(
        backgroundColor: AppColors.danger,
        foregroundColor: Colors.white,
      ).withPressMark(context),
    ),
    true,
  ),
  '옅은 빨강': (
    _styled(
      (context) => FilledButton.styleFrom(
        backgroundColor: context.colors.dangerLight,
        foregroundColor: AppColors.danger,
      ).withPressMark(context),
    ),
    false,
  ),
  '떠 있는': (
    const StrongPressMark(
      child: FloatingActionButton(onPressed: _tap, child: Icon(Icons.add)),
    ),
    true,
  ),
  '나뉜': (
    SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 0, label: Text('날짜')),
        ButtonSegment(value: 1, label: Text('도시')),
      ],
      selected: const {0},
      onSelectionChanged: (_) {},
    ),
    false,
  ),
  '칩': (
    FilterChip(label: const Text('하늘'), selected: true, onSelected: (_) {}),
    false,
  ),
  '앱바의 뒤로': (
    _bar(
      const IconButton(onPressed: _tap, icon: Icon(Icons.close)),
      const IconButton(onPressed: null, icon: Icon(Icons.search)),
    ),
    false,
  ),
};

void main() {
  for (final dark in [false, true]) {
    final theme = dark ? darkTheme : lightTheme;
    final plain = dark ? PressMark.onDark : PressMark.onLight;
    Widget page(Widget child) =>
        MaterialApp(theme: theme, home: Scaffold(body: Center(child: child)));
    final shade = dark ? '어두운' : '밝은';

    testWidgets(
      'Flutter 버튼도 같은 색 한 겹으로 반응하고 떼면 0.24초 안에 사라진다 · $shade 화면',
      (tester) async {
        for (final MapEntry(key: name, value: (button, strong))
            in _buttons.entries) {
          await tester.pumpWidget(page(button));
          await tester.pumpAndSettle();
          final rest = await Frame.of(tester);
          final finger = await holdAt(tester, pressables(tester).first.point);
          expect(strangeMarks(tester), isEmpty, reason: name);
          expect(
            [for (final ink in inks(tester)) (ink as InkHighlight).color],
            [strong ? PressMark.onStrong : plain],
            reason: name,
          );
          expect(
            rest.changed(await Frame.of(tester)),
            isNotEmpty,
            reason: name,
          );
          await finger.up();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 220));
          await tester.pump(const Duration(milliseconds: 20));
          expect(inks(tester), isEmpty, reason: name);
          await tester.pumpAndSettle();
        }
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );

    testWidgets('따로 놓인 네모와 동그라미, 스위치도 같은 색으로 덮는다 · $shade 화면', (tester) async {
      for (final (name, control, beside) in [
        ('네모', Checkbox(value: false, onChanged: (_) {}), const Offset(14, 0)),
        (
          '동그라미',
          RadioGroup<int>(
            groupValue: 0,
            onChanged: (_) {},
            child: const Radio<int>(value: 1),
          ),
          const Offset(14, 0),
        ),
        // 꺼진 스위치의 손잡이는 왼쪽에 있고, 표시는 그 둘레에 난다.
        ('스위치', Switch(value: false, onChanged: (_) {}), const Offset(-10, 18)),
      ]) {
        await tester.pumpWidget(page(control));
        await tester.pumpAndSettle();
        final center = tester.getCenter(find.byWidget(control));
        final finger = await holdAt(tester, center);
        await tester.pump(const Duration(milliseconds: 100));
        final held = await Frame.of(tester);
        final spot = center + beside;
        expect(
          held.at(spot),
          within<Color>(
            distance: .02,
            from: Color.alphaBlend(plain, theme.scaffoldBackgroundColor),
          ),
          reason: name,
        );
        await finger.cancel();
        await tester.pumpAndSettle();
      }
    });

    test('바탕에 맞는 색을 고른다 · $shade 화면', () {
      final colors = theme.extension<AppColorsExtension>()!;
      for (final surface in [
        colors.surface,
        colors.background,
        colors.catBackground,
        colors.dangerLight,
        colors.successLight,
        colors.primary.withValues(alpha: .08),
        Colors.transparent,
      ]) {
        expect(PressMark.on(surface, theme), plain, reason: '$surface');
      }
      for (final surface in [
        colors.primary,
        colors.buttonBackground,
        colors.danger,
        Colors.black,
        Colors.black54,
        Colors.black.withAlpha(90),
      ]) {
        expect(
          PressMark.on(surface, theme),
          PressMark.onStrong,
          reason: '$surface',
        );
      }
      expect(PressMark.on(Colors.white, theme), PressMark.onLight);
    });
  }
}
