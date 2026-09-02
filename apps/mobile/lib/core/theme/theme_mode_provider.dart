import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _themeModeKey = 'app_theme_mode';

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>(
  (ref) => ThemeModeNotifier(),
);

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  /// [initialMode] is resolved before `runApp`, so the stored value is already
  /// applied to the first frame. Re-reading it asynchronously here would push a
  /// second theme frame and make startup flicker.
  ThemeModeNotifier({ThemeMode initialMode = ThemeMode.system})
    : super(initialMode);

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode.name);
  }
}
