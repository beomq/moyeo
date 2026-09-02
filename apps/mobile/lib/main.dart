import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:moyeo/app/app.dart';
import 'package:moyeo/app/app_bootstrap.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';

void main() async {
  final bootstrap = await bootstrapApp();
  // The layout is designed for a single portrait column on every device, so
  // rotation is locked here as well as in the platform manifests.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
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

/// Resolves the startup theme before the first frame.
///
/// Defaults to [ThemeMode.system] so the very first Flutter frame matches the
/// native launch screen, which already follows the OS appearance. Returning a
/// fixed mode here makes a dark device flash light before settling.
Future<ThemeMode> _loadInitialThemeMode() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('app_theme_mode');
  if (saved == null) return ThemeMode.system;
  return ThemeMode.values.firstWhere(
    (e) => e.name == saved,
    orElse: () => ThemeMode.system,
  );
}
