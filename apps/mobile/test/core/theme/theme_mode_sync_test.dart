import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/native_theme_sync.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'selected theme is persisted and synchronized to the native app',
    () async {
      // Given
      final native = _RecordingNativeThemeSync();
      final notifier = ThemeModeNotifier(nativeThemeSync: native);

      // When
      await notifier.setThemeMode(ThemeMode.dark);

      // Then
      final prefs = await SharedPreferences.getInstance();
      expect(notifier.state, ThemeMode.dark);
      expect(prefs.getString(themeModePreferenceKey), 'dark');
      expect(native.appliedModes, [ThemeMode.dark]);
    },
  );
}

final class _RecordingNativeThemeSync implements NativeThemeSync {
  final appliedModes = <ThemeMode>[];

  @override
  Future<void> apply(ThemeMode mode) async {
    appliedModes.add(mode);
  }
}
