import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';
import 'package:moyeo/core/util/trip_pictures.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/core/config.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/push_inbox.dart';
import 'package:moyeo/core/util/push_installation.dart';

typedef SupabaseInitializer =
    Future<void> Function({
      required String url,
      required String publishableKey,
    });
typedef AsyncBootstrapInitializer = Future<void> Function();
typedef KakaoInitializer = void Function(String nativeAppKey);

/// Injectable SDK boundaries keep startup deterministic and make the
/// fail-closed path testable without contacting external services.
final class BootstrapInitializers {
  const BootstrapInitializers({
    this.initializeSupabase = _initializeSupabase,
    this.initializeFirebase = _initializeFirebase,
    this.initializePushNotifications = _initializePushNotifications,
    this.initializeDI = _initializeDI,
    this.initializeKakao = _initializeKakao,
  });

  final SupabaseInitializer initializeSupabase;
  final AsyncBootstrapInitializer initializeFirebase;
  final AsyncBootstrapInitializer initializePushNotifications;
  final AsyncBootstrapInitializer initializeDI;
  final KakaoInitializer initializeKakao;
}

sealed class BootstrapResult {
  const BootstrapResult();

  bool get isReady;
}

final class BootstrapReady extends BootstrapResult {
  const BootstrapReady();

  @override
  bool get isReady => true;
}

final class BootstrapFailure extends BootstrapResult {
  const BootstrapFailure({required this.code});

  final String code;

  @override
  bool get isReady => false;
}

/// Validates compile-time configuration before any SDK or DI initializer.
///
/// Configuration failures are returned as data so `main` can always call
/// `runApp` and present a stable Korean fatal screen instead of crashing before
/// Flutter renders anything.
Future<BootstrapResult> bootstrapApp({
  ClientConfig? config,
  bool localPreview = false,
  BootstrapInitializers initializers = const BootstrapInitializers(),
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  final resolvedConfig = config ?? const ClientConfig.fromEnvironment();
  try {
    final validatedConfig =
        localPreview
            ? resolvedConfig.validatedForLocalPreview(isDebugBuild: kDebugMode)
            : resolvedConfig.validated();
    await initializers.initializeSupabase(
      url: validatedConfig.supabaseUrl,
      publishableKey: validatedConfig.supabasePublishableKey,
    );

    // Firebase and push are optional at runtime when the provider is not
    // configured. Preserve the existing best-effort behavior on valid config.
    try {
      await initializers.initializeFirebase();
      await initializers.initializePushNotifications();
    } catch (_) {
      // Provider errors can contain configuration details. Keep diagnostics
      // stable and never print raw SDK messages or client values.
      debugPrint('Firebase/FCM initialization skipped or failed');
    }

    await initializers.initializeDI();
    if (validatedConfig.kakaoNativeAppKey.isNotEmpty) {
      initializers.initializeKakao(validatedConfig.kakaoNativeAppKey);
    }
    return const BootstrapReady();
  } on ConfigException catch (error) {
    return BootstrapFailure(code: error.stableCode);
  } catch (_) {
    // Do not surface SDK exception text, URLs, tokens, or native errors in the
    // UI. A stable code gives support a safe diagnostic without leaking data.
    return const BootstrapFailure(code: 'initialization_failed');
  }
}

/// Rendered when client configuration is missing or malformed. This widget is
/// deliberately independent from Riverpod, Supabase, Firebase, and GoRouter.
final class BootstrapFailureApp extends StatelessWidget {
  const BootstrapFailureApp({required this.failure, super.key});

  final BootstrapFailure failure;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ko', 'KR'),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 56),
                const SizedBox(height: 20),
                const Text(
                  '앱 설정 오류',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  '앱을 시작할 수 없어요.\n필수 설정이 누락되었거나 올바르지 않아요.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Text(
                  '오류 코드: ${failure.code}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _initializeSupabase({
  required String url,
  required String publishableKey,
}) async {
  await Supabase.initialize(url: url, publishableKey: publishableKey);
  keepPicturesForSessions(Supabase.instance.client);
}

/// Empties the pictures when the session changes hands.
void watchPictureSession(
  Stream<AuthState> changes,
  Session? Function() current,
  TripPictures pictures,
) {
  changes.listen(
    (state) => pictures.accountIsLater(state.session?.user.id),
    // A sign-out can drop the session and then throw before it says signedOut.
    // An error that leaves the session, such as a lost connection, empties
    // nothing.
    onError: (Object _) {
      if (current() == null) pictures.accountIsLater(null);
    },
  );
}

/// The pictures kept on this device belong to the signed-in account: signing
/// out or switching empties them. Every start that opens Supabase calls this.
void keepPicturesForSessions(SupabaseClient client) {
  final pictures = TripPictures.shared = TripPictures.supabase(() => client);
  watchPictureSession(
    client.auth.onAuthStateChange,
    () => client.auth.currentSession,
    pictures,
  );
}

Future<void> _initializeFirebase() => Firebase.initializeApp();

Future<void> _initializePushNotifications() async {
  sl.registerLazySingleton<PushDevice>(FirebasePushDevice.new);
  sl.registerLazySingleton<PushInbox>(FirebasePushInbox.new);
}

Future<void> _initializeDI() => initDI();

void _initializeKakao(String nativeAppKey) {
  KakaoSdk.init(nativeAppKey: nativeAppKey);
}
