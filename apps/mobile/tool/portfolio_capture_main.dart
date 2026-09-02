import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/app/app.dart';
import 'package:moyeo/app/app_bootstrap.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';

Future<void> main() async {
  const accessToken = String.fromEnvironment('MOYEO_DEMO_ACCESS_TOKEN');
  const refreshToken = String.fromEnvironment('MOYEO_DEMO_REFRESH_TOKEN');
  if (accessToken.isEmpty || refreshToken.isEmpty) {
    throw StateError('Portfolio demo session defines are required.');
  }

  final bootstrap = await bootstrapApp();
  if (bootstrap case final BootstrapFailure failure) {
    runApp(BootstrapFailureApp(failure: failure));
    return;
  }

  await Supabase.instance.client.auth.setSession(
    refreshToken,
    accessToken: accessToken,
  );
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString(themeModePreferenceKey);
  final initialThemeMode = ThemeMode.values.firstWhere(
    (mode) => mode.name == saved,
    orElse: () => ThemeMode.system,
  );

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
