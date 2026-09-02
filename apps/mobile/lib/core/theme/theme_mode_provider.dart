import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moyeo/core/theme/native_theme_sync.dart';

const themeModePreferenceKey = 'app_theme_mode';

final nativeThemeSyncProvider = Provider<NativeThemeSync>(
  (ref) => const MethodChannelNativeThemeSync(),
);

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>(
  (ref) =>
      ThemeModeNotifier(nativeThemeSync: ref.watch(nativeThemeSyncProvider)),
);

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier({
    ThemeMode initialMode = ThemeMode.system,
    NativeThemeSync? nativeThemeSync,
  }) : _nativeThemeSync =
           nativeThemeSync ?? const MethodChannelNativeThemeSync(),
       super(initialMode);

  final NativeThemeSync _nativeThemeSync;

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(themeModePreferenceKey, mode.name);
    // Android 12 can recreate the Activity when the application night mode
    // changes, so persist first and only then notify the platform.
    await _nativeThemeSync.apply(mode);
  }
}
