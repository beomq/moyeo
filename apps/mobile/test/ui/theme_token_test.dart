import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/trip_range_calendar.dart';

import '../support/golden_fonts.dart';

class _JanuaryCalendar extends TripRangeCalendar {
  @override
  DateTime now() => DateTime(2027, 1, 1);
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final (first, last, start, end) in [
    (
      DateTime(2026, 12, 27),
      DateTime(2026, 12, 29),
      '2026-12-27',
      '2026-12-29',
    ),
    (DateTime(2026, 12, 27), DateTime(2027, 1, 2), '2026-12-27', '2027-01-02'),
    (DateTime(2027, 12, 27), DateTime(2027, 12, 29), '12월 27일', '12월 29일'),
  ]) {
    testWidgets('2027년 1월에 기간 양끝의 연도 표기를 맞춘다 · $start – $end', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          supportedLocales: const [Locale('ko')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(),
        ),
      );
      final selection = DateTimeRange(start: first, end: last);
      final result = showDateRangePicker(
        context: tester.element(find.byType(Scaffold)),
        calendarDelegate: _JanuaryCalendar(),
        firstDate: DateTime(2026),
        lastDate: DateTime(2028),
        initialDateRange: selection,
      );
      await tester.pumpAndSettle();
      for (final label in [start, end]) {
        final text = find.descendant(
          of: find.byType(AppBar),
          matching: find.text(label),
        );
        expect(
          tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
          isFalse,
        );
      }
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(await result, selection);
    });
  }

  for (final theme in [lightTheme, darkTheme]) {
    testWidgets('기간 선택 화면의 상태 표시줄이 바탕과 구분된다 · ${theme.brightness.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding =
          tester.view.viewPadding = const FakeViewPadding(top: 44);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const Scaffold()),
      );
      final result = showDateRangePicker(
        context: tester.element(find.byType(Scaffold)),
        firstDate: DateTime(2026, 12, 27),
        lastDate: DateTime(2027, 1, 2),
      );
      await tester.pumpAndSettle();

      final view = tester.binding.renderViews.single;
      final style = view.debugLayer!.find<SystemUiOverlayStyle>(
        const Offset(195, 22),
      );
      expect(style?.statusBarBrightness, theme.brightness);
      expect(
        style?.statusBarIconBrightness,
        theme.brightness == Brightness.light
            ? Brightness.dark
            : Brightness.light,
      );
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });
  }

  test('theme source has no global ThemeMode color hack', () {
    final themeSource =
        File('lib/core/theme/app_theme.dart').readAsStringSync();
    final appSource = File('lib/app/app.dart').readAsStringSync();

    expect(themeSource, isNot(contains('class ThemeColor')));
    expect(themeSource, isNot(contains('globalThemeMode')));
    expect(appSource, isNot(contains('AppColors.globalThemeMode')));
  });

  test('theme source uses only bundled SUIT font weights', () {
    final themeSource =
        File('lib/core/theme/app_theme.dart').readAsStringSync();
    final componentSource =
        File('lib/core/theme/app_component_themes.dart').readAsStringSync();

    expect(themeSource, isNot(contains('FontWeight.w800')));
    expect(themeSource, isNot(contains('FontWeight.w900')));
    expect(componentSource, isNot(contains('FontWeight.w800')));
    expect(componentSource, isNot(contains('FontWeight.w900')));
  });

  test('bundled SUIT font assets are real sfnt files', () {
    for (final path in const [
      'assets/fonts/SUIT-Regular.ttf',
      'assets/fonts/SUIT-Medium.ttf',
      'assets/fonts/SUIT-SemiBold.ttf',
      'assets/fonts/SUIT-Bold.ttf',
    ]) {
      final bytes = File(path).readAsBytesSync();
      final header = String.fromCharCodes(bytes.take(4));

      expect(bytes.length, greaterThan(500000), reason: path);
      expect(
        header == '\u0000\u0001\u0000\u0000' || header == 'OTTO',
        isTrue,
        reason: path,
      );
    }
  });

  testWidgets(
    'context colors resolve independently for light and dark themes',
    (tester) async {
      final seen = <Brightness, AppColorsExtension>{};

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Theme(
            data: lightTheme,
            child: Builder(
              builder: (context) {
                seen[Brightness.light] = AppColors.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Theme(
            data: darkTheme,
            child: Builder(
              builder: (context) {
                seen[Brightness.dark] = AppColors.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(seen[Brightness.light]!.primary, const Color(0xFF4F46E5));
      expect(seen[Brightness.dark]!.primary, const Color(0xFF6B66CC));
      expect(seen[Brightness.light]!.textPrimary, const Color(0xFF111827));
      expect(seen[Brightness.dark]!.textPrimary, const Color(0xFFE8E8F0));
    },
  );
}
