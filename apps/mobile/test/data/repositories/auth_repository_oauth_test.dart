import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/config.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SupabaseClient client;
  late AuthRepository repository;
  late _RecordingUrlLauncher launcher;
  late UrlLauncherPlatform originalLauncher;

  setUp(() {
    originalLauncher = UrlLauncherPlatform.instance;
    launcher = _RecordingUrlLauncher();
    UrlLauncherPlatform.instance = launcher;
    client = SupabaseClient(
      'https://fixture.supabase.co',
      'fixture-anon-key',
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/auth/v1/user');
        return http.Response(
          jsonEncode({
            'id': 'oauth-user',
            'app_metadata': <String, Object?>{},
            'user_metadata': <String, Object?>{},
            'aud': 'authenticated',
            'created_at': '2026-01-01T00:00:00Z',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    repository = AuthRepository(client: client);
  });

  tearDown(() {
    client.dispose();
    UrlLauncherPlatform.instance = originalLauncher;
  });

  test('Google OAuth opens in the in-app browser', () async {
    await repository.signInWithGoogle();

    expect(launcher.launches, hasLength(1));
    expect(
      launcher.launches.single.options.mode,
      PreferredLaunchMode.inAppBrowserView,
    );
    expect(
      Uri.parse(launcher.launches.single.url).queryParameters,
      containsPair('provider', 'google'),
    );
  });

  test('Kakao SDK failure falls back to the in-app browser', () async {
    await repository.signInWithKakao();

    expect(launcher.launches, hasLength(1));
    expect(
      launcher.launches.single.options.mode,
      PreferredLaunchMode.inAppBrowserView,
    );
    expect(
      Uri.parse(launcher.launches.single.url).queryParameters,
      containsPair('provider', 'kakao'),
    );
  });

  test('OAuth callback dismisses the in-app browser', () async {
    await repository.signInWithGoogle();

    // Subscribe to the exact close signal before the public callback API
    // stores the returned session and emits AuthChangeEvent.signedIn.
    final closed = launcher.nextClose;
    await client.auth.getSessionFromUrl(
      Uri.parse(
        '${Config.loginCallbackDeepLink}#access_token=fixture-access-token'
        '&expires_in=3600&refresh_token=fixture-refresh-token'
        '&token_type=bearer',
      ),
    );

    await closed.timeout(const Duration(seconds: 1));
    expect(launcher.closeCount, 1);
  });
}

class _LaunchRecord {
  const _LaunchRecord(this.url, this.options);

  final LaunchOptions options;
  final String url;
}

class _RecordingUrlLauncher extends UrlLauncherPlatform {
  final launches = <_LaunchRecord>[];
  var closeCount = 0;
  Completer<void> _nextClose = Completer<void>();

  @override
  LinkDelegate? get linkDelegate => null;

  Future<void> get nextClose => _nextClose.future;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launches.add(_LaunchRecord(url, options));
    return true;
  }

  @override
  Future<void> closeWebView() async {
    closeCount += 1;
    _nextClose.complete();
    _nextClose = Completer<void>();
  }
}
