import 'package:flutter_test/flutter_test.dart';

import 'package:moyeo/app/app_bootstrap.dart';
import 'package:moyeo/core/config.dart';

void main() {
  const validConfig = ClientConfig(
    supabaseUrl: 'https://fixture.supabase.co',
    supabasePublishableKey: 'sb_publishable_fixture_key',
    nativeScheme: Config.nativeScheme,
    kakaoNativeAppKey: 'fixture-kakao-key',
  );

  test('valid configuration preserves startup order and reaches DI', () async {
    final calls = <String>[];
    final result = await bootstrapApp(
      config: validConfig,
      initializers: BootstrapInitializers(
        initializeSupabase: ({required url, required publishableKey}) async {
          calls.add('supabase:$url:$publishableKey');
        },
        initializeFirebase: () async => calls.add('firebase'),
        initializePushNotifications: () async => calls.add('push'),
        initializeDI: () async => calls.add('di'),
        initializeKakao: (key) => calls.add('kakao:$key'),
      ),
    );

    expect(result, isA<BootstrapReady>());
    expect(calls, <String>[
      'supabase:https://fixture.supabase.co:sb_publishable_fixture_key',
      'firebase',
      'push',
      'di',
      'kakao:fixture-kakao-key',
    ]);
  });

  testWidgets(
    'invalid config returns a Korean fatal surface and initializes nothing',
    (tester) async {
      final calls = <String>[];
      const invalidConfig = ClientConfig(
        supabaseUrl: '',
        supabasePublishableKey: 'sb_publishable_fixture_key',
        nativeScheme: Config.nativeScheme,
      );

      final result = await bootstrapApp(
        config: invalidConfig,
        initializers: BootstrapInitializers(
          initializeSupabase: ({required url, required publishableKey}) async {
            calls.add('supabase');
          },
          initializeFirebase: () async => calls.add('firebase'),
          initializePushNotifications: () async => calls.add('push'),
          initializeDI: () async => calls.add('di'),
          initializeKakao: (_) => calls.add('kakao'),
        ),
      );

      expect(result, isA<BootstrapFailure>());
      expect(calls, isEmpty);

      await tester.pumpWidget(
        BootstrapFailureApp(failure: result as BootstrapFailure),
      );
      expect(find.text('앱 설정 오류'), findsOneWidget);
      expect(find.textContaining('앱을 시작할 수 없습니다'), findsOneWidget);
      expect(find.textContaining('https://'), findsNothing);
      expect(find.textContaining('sb_publishable'), findsNothing);
    },
  );

  test('Firebase failure remains best-effort on valid configuration', () async {
    final calls = <String>[];
    final result = await bootstrapApp(
      config: validConfig,
      initializers: BootstrapInitializers(
        initializeSupabase: ({required url, required publishableKey}) async {},
        initializeFirebase: () async => throw StateError('synthetic'),
        initializePushNotifications: () async => calls.add('push'),
        initializeDI: () async => calls.add('di'),
      ),
    );

    expect(result, isA<BootstrapReady>());
    expect(calls, <String>['di']);
  });
}
