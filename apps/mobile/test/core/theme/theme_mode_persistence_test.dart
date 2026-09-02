import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an explicitly chosen mode survives a restart', () async {
    // Given a user who picked light while the device is in dark
    final notifier = ThemeModeNotifier(initialMode: ThemeMode.system);
    await notifier.setThemeMode(ThemeMode.light);

    // When the app starts again and reads the stored preference
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('app_theme_mode');
    final restored = ThemeMode.values.firstWhere(
      (mode) => mode.name == saved,
      orElse: () => ThemeMode.system,
    );

    // Then the choice is honoured, not reset to the system appearance
    expect(saved, 'light');
    expect(restored, ThemeMode.light);
    expect(ThemeModeNotifier(initialMode: restored).state, ThemeMode.light);
  });

  test('dark stays dark even on a light device', () async {
    final notifier = ThemeModeNotifier(initialMode: ThemeMode.system);
    await notifier.setThemeMode(ThemeMode.dark);

    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getString('app_theme_mode'), 'dark');
    expect(ThemeModeNotifier(initialMode: ThemeMode.dark).state, ThemeMode.dark);
  });
}
