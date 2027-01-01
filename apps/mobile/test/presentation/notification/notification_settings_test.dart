import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/push_installation.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/notification_settings_repository.dart';
import 'package:moyeo/presentation/profile/widgets/profile_settings_card.dart';

const _viewer = WorkspaceViewerIdentity(userId: 'me', generation: 1);

class _Settings extends Fake implements NotificationSettingsRepository {
  NotificationSettings stored = const NotificationSettings();
  bool offline = false;
  final saved = <String>[];
  Completer<void>? held;

  @override
  Future<NotificationSettings> read(String user) async {
    if (offline) throw TimeoutException('offline');
    return stored;
  }

  @override
  Future<void> save(String user, NotificationSettings settings) async {
    await held?.future;
    if (offline) throw TimeoutException('offline');
    stored = settings;
    saved.add(
      '$user ${settings.enabled} ${settings.memberJoin} ${settings.moneyRequest}',
    );
  }
}

class _Device extends Fake implements PushDevice {
  PushPermission allowed = PushPermission.refused;
  int opened = 0;

  @override
  Stream<String> get changes => const Stream.empty();
  @override
  Future<PushPermission> permission() async => allowed;
  @override
  Future<void> openSettings() async => opened++;
}

class _Subscriptions extends Fake implements PushSubscriptions {
  @override
  String? get current => 'me';
}

void main() {
  late _Settings settings;
  late _Device device;

  setUp(() {
    settings = _Settings();
    device = _Device();
    sl.registerSingleton<NotificationSettingsRepository>(settings);
    // Made inside the test: its queue has to run on the clock of the test.
    sl.registerLazySingleton(
      () => PushNotificationHelper(_Subscriptions(), device),
    );
    addTearDown(() async {
      await sl.unregister<NotificationSettingsRepository>();
      await sl.unregister<PushNotificationHelper>();
    });
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentWorkspaceViewerProvider.overrideWithValue(_viewer)],
        child: MaterialApp(
          theme: lightTheme,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: ProfileSettingsCard(
                profile: UserProfile(
                  id: 'me',
                  email: 'me@example.com',
                  name: '나',
                  createdAt: '2026-01-01T00:00:00Z',
                  baseCurrency: 'KRW',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('알림 설정'));
    await tester.pumpAndSettle();
  }

  bool on(WidgetTester tester, String title) =>
      tester
          .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title))
          .value;

  testWidgets('each kind and all of them can be switched off', (tester) async {
    await open(tester);
    await tester.tap(find.text('정산과 회비'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('알림 받기'));
    await tester.pumpAndSettle();
    expect(settings.saved, ['me true true false', 'me false true false']);
    expect(on(tester, '새 멤버'), isFalse);
    await tester.tap(find.text('새 멤버'));
    await tester.pumpAndSettle();
    expect(settings.saved, hasLength(2));
    await tester.tap(find.text('알림 받기'));
    await tester.pumpAndSettle();
    expect(settings.saved.last, 'me true true false');
    expect(on(tester, '새 멤버'), isTrue);
    expect(on(tester, '정산과 회비'), isFalse);
  });

  testWidgets('a change that was not saved goes back and says so', (
    tester,
  ) async {
    await open(tester);
    final gate = settings.held = Completer<void>();
    await tester.tap(find.text('새 멤버'));
    await tester.pump();
    expect(on(tester, '새 멤버'), isFalse);
    settings.offline = true;
    gate.complete();
    await tester.pumpAndSettle();
    expect(on(tester, '새 멤버'), isTrue);
    expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
  });

  testWidgets('a phone that refuses is told with the way to its settings', (
    tester,
  ) async {
    await sl<PushNotificationHelper>().viewerChanged('me');
    await open(tester);
    await tester.tap(find.textContaining('휴대폰 설정에서 모여행 알림이 꺼져'));
    expect(device.opened, 1);
  });
}
