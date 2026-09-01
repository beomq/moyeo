import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moyeo/app/app.dart';
import 'package:moyeo/app/app_bootstrap.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';

void main() async {
  final bootstrap = await bootstrapApp();
  if (bootstrap case final BootstrapFailure failure) {
    runApp(BootstrapFailureApp(failure: failure));
    return;
  }
  final initialThemeMode = await _loadInitialThemeMode();
  runApp(
    ProviderScope(
      overrides: [
        themeModeProvider.overrideWith(
          (ref) => ThemeModeNotifier(initialMode: initialThemeMode),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

Future<ThemeMode> _loadInitialThemeMode() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('app_theme_mode');
  if (saved == null) return ThemeMode.light;
  return ThemeMode.values.firstWhere(
    (e) => e.name == saved,
    orElse: () => ThemeMode.light,
  );
}
