import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/widgets/profile_settings_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const profile = UserProfile(
    id: 'user-1',
    email: 'traveler@example.com',
    name: '여행자',
    createdAt: '2026-07-02T00:00:00Z',
    baseCurrency: 'KRW',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'theme mode provider keeps its startup mode and persists every option',
    () async {
      // The startup mode is resolved before runApp, so the notifier must keep
      // it. Re-reading storage here would push a second theme frame and make
      // launch flicker.
      final notifier = ThemeModeNotifier(initialMode: ThemeMode.light);
      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, ThemeMode.light);

      await notifier.setThemeMode(ThemeMode.dark);
      var prefs = await SharedPreferences.getInstance();
      expect(notifier.state, ThemeMode.dark);
      expect(prefs.getString('app_theme_mode'), 'dark');

      await notifier.setThemeMode(ThemeMode.system);
      prefs = await SharedPreferences.getInstance();
      expect(notifier.state, ThemeMode.system);
      expect(prefs.getString('app_theme_mode'), 'system');

      await notifier.setThemeMode(ThemeMode.light);
      prefs = await SharedPreferences.getInstance();
      expect(notifier.state, ThemeMode.light);
      expect(prefs.getString('app_theme_mode'), 'light');

      notifier.dispose();
    },
  );

  testWidgets('profile theme selector is semantic and at least 44dp tall', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    await tester.pumpProfileSettings(profile);
    await tester.pump();

    expect(find.bySemanticsLabel('화면 테마, 현재 시스템 설정'), findsOneWidget);

    final themeTile = find.widgetWithText(ListTile, '화면 테마');
    expect(themeTile, findsOneWidget);
    expect(tester.getSize(themeTile).height, greaterThanOrEqualTo(44));

    await tester.tap(themeTile);
    await tester.pumpAndSettle();

    for (final label in ['시스템 설정', '라이트', '다크']) {
      final option = find.ancestor(
        of: find.text(label).last,
        matching: find.byType(RadioListTile<ThemeMode>),
      );
      expect(option, findsOneWidget);
      expect(tester.getSize(option).height, greaterThanOrEqualTo(44));
    }

    semantics.dispose();
  });

  testWidgets('profile theme selector changes and persists dark mode', (
    tester,
  ) async {
    await tester.pumpProfileSettings(profile);
    await tester.pump();

    await tester.tap(find.widgetWithText(ListTile, '화면 테마'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다크').last);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_theme_mode'), 'dark');
    expect(find.bySemanticsLabel('화면 테마, 현재 다크'), findsOneWidget);
  });
}

extension on WidgetTester {
  Future<void> pumpProfileSettings(UserProfile profile) {
    return pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: lightTheme,
          darkTheme: darkTheme,
          home: Scaffold(body: ProfileSettingsCard(profile: profile)),
        ),
      ),
    );
  }
}
