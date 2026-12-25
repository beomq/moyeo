import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/app/app.dart';
import 'package:moyeo/app/app_bootstrap.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/native_theme_sync.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';

import 'native_isolation.dart';

const _localEmail = String.fromEnvironment('MOYEO_LOCAL_TEST_EMAIL');
const _localPassword = String.fromEnvironment('MOYEO_LOCAL_TEST_PASSWORD');

Future<void> main() async {
  if (!kDebugMode) {
    runApp(
      const BootstrapFailureApp(
        failure: BootstrapFailure(code: 'local_preview_requires_debug'),
      ),
    );
    return;
  }

  if (const bool.fromEnvironment('MOYEO_QA_LOOPBACK_ONLY')) {
    // Initialize the Flutter binding and runApp in the same guarded zone.
    return HttpOverrides.runWithHttpOverrides(
      _startPreview,
      NativePreviewHttp(),
    );
  }
  return _startPreview();
}

Future<void> _startPreview() async {
  final bootstrap = await bootstrapApp(
    config: const ClientConfig.fromEnvironment(),
    localPreview: true,
    initializers: BootstrapInitializers(
      initializeSupabase: ({required url, required publishableKey}) async {
        await Supabase.initialize(url: url, publishableKey: publishableKey);
        keepPicturesForSessions(Supabase.instance.client);
      },
      initializeFirebase: _skipProvider,
      initializePushNotifications: _skipProvider,
      initializeDI: initDI,
      initializeKakao: _skipKakao,
    ),
  );
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  if (bootstrap case final BootstrapFailure failure) {
    runApp(BootstrapFailureApp(failure: failure));
    return;
  }

  try {
    if (_localEmail.isEmpty || _localPassword.isEmpty) {
      throw const FormatException('missing local fixture credentials');
    }
    await Supabase.instance.client.auth.signInWithPassword(
      email: _localEmail,
      password: _localPassword,
    );
  } catch (_) {
    runApp(
      const BootstrapFailureApp(
        failure: BootstrapFailure(code: 'local_test_auth_failed'),
      ),
    );
    return;
  }

  final initialThemeMode = await _loadInitialThemeMode();
  await const MethodChannelNativeThemeSync().apply(initialThemeMode);
  debugPrint('Local Supabase session ready on 127.0.0.1:56321');
  runApp(
    ProviderScope(
      overrides: [
        themeModeProvider.overrideWith(
          (ref) => ThemeModeNotifier(
            initialMode: initialThemeMode,
            nativeThemeSync: ref.watch(nativeThemeSyncProvider),
          ),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

Future<void> _skipProvider() async {}

void _skipKakao(String _) {}

Future<ThemeMode> _loadInitialThemeMode() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString(themeModePreferenceKey);
  if (saved == null) return ThemeMode.system;
  return ThemeMode.values.firstWhere(
    (mode) => mode.name == saved,
    orElse: () => ThemeMode.system,
  );
}
