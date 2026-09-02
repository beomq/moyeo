import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/native_theme_sync.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/widgets/profile_settings_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('theme selector persists and syncs the selected dark mode', (
    tester,
  ) async {
    // Given
    final native = _RecordingNativeThemeSync();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nativeThemeSyncProvider.overrideWithValue(native)],
        child: MaterialApp(
          theme: lightTheme,
          darkTheme: darkTheme,
          home: const Scaffold(body: ProfileSettingsCard(profile: _profile)),
        ),
      ),
    );

    // When
    await tester.tap(find.text('화면 테마'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다크').last);
    await tester.pumpAndSettle();

    // Then
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(themeModePreferenceKey), 'dark');
    expect(native.appliedModes, [ThemeMode.dark]);
  });
}

final class _RecordingNativeThemeSync implements NativeThemeSync {
  final appliedModes = <ThemeMode>[];

  @override
  Future<void> apply(ThemeMode mode) async {
    appliedModes.add(mode);
  }
}

const _profile = UserProfile(
  id: 'user-1',
  email: 'traveler@example.com',
  name: '여행자',
  createdAt: '2026-07-02T00:00:00Z',
  baseCurrency: 'KRW',
);
