import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';

void main() {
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
