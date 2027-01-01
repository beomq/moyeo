import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_type_selector.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_visibility_selector.dart';
import 'package:moyeo/presentation/personal_history/personal_visit_precision_selector.dart';

import '../support/golden_fonts.dart';

double _contrast(Color a, Color b) {
  final light = [a.computeLuminance(), b.computeLuminance()];
  return (light.reduce(max) + .05) / (light.reduce(min) + .05);
}

void main() {
  setUpAll(loadGoldenFonts);

  final chosen = <String, Widget>{
    for (final visibility in ExpenseVisibility.values)
      '공개 범위 ${visibility.name}': ExpenseVisibilitySelector(
        visibility: visibility,
        onChanged: (_) {},
      ),
    '정산 용도': ExpenseTypeSelector(
      selectedType: 'personal',
      onTypeChanged: (_) {},
    ),
    '기간 단위': PersonalVisitPrecisionSelector(
      value: PersonalVisitDatePrecision.month,
      keyPrefix: 'precision',
      enabled: true,
      onChanged: (_) {},
    ),
    '고른 칩': AppChip(
      label: '세로형 4:5',
      variant: AppChipVariant.primary,
      selected: true,
      onTap: () {},
    ),
    '도시별 일정 범위': AppChip(
      label: '전체 일정',
      compact: true,
      selected: true,
      onTap: () {},
    ),
    '고른 그림 버튼': AppIconButton(
      icon: Icons.map_outlined,
      variant: AppIconButtonVariant.primary,
      selected: true,
      onPressed: () {},
    ),
  };

  for (final theme in [lightTheme, darkTheme]) {
    for (final MapEntry(key: name, value: child) in chosen.entries) {
      testWidgets('고른 것의 글자와 그림이 바탕과 구분된다 · $name · ${theme.brightness.name}', (
        tester,
      ) async {
        const page = Key('page');
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: RepaintBoundary(
              key: page,
              child: Scaffold(
                body: Center(child: SizedBox(width: 358, child: child)),
              ),
            ),
          ),
        );
        final image =
            await tester
                .renderObject<RenderRepaintBoundary>(find.byKey(page))
                .toImage();
        final bytes =
            (await tester.runAsync(
              () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
            ))!;

        /// [box]에서 [ink]를 빼고 가장 넓게 칠해진 색.
        Color behind(Rect box, Color ink) {
          final count = <int, int>{};
          for (var y = box.top.floor(); y < box.bottom.ceil(); y++) {
            for (var x = box.left.floor(); x < box.right.ceil(); x++) {
              final pixel = bytes.getUint32((y * image.width + x) * 4);
              if (Color(0xFF000000 | pixel >> 8) == ink) continue;
              count.update(pixel, (n) => n + 1, ifAbsent: () => 1);
            }
          }
          final rgba =
              count.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
          return Color(0xFF000000 | rgba >> 8);
        }

        final glyphs = find.descendant(
          of:
              child is ExpenseTypeSelector
                  ? find.byKey(const ValueKey('expense-type-personal'))
                  : find.byType(child.runtimeType),
          matching: find.byType(RichText),
        );
        expect(glyphs, findsWidgets);
        for (final element in glyphs.evaluate()) {
          final text = (element.widget as RichText).text as TextSpan;
          final isIcon = text.style!.fontFamily == 'MaterialIcons';
          final box = tester.getRect(find.byWidget(element.widget));
          expect(
            _contrast(text.style!.color!, behind(box, text.style!.color!)),
            greaterThanOrEqualTo(isIcon ? 3 : 4.5),
            reason: text.toPlainText(),
          );
        }
        image.dispose();
      });
    }
  }
}
