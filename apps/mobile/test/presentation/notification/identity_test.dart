import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/push_installation.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/presentation/notification/screens/notification_screen.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/notification_repository.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'push_session_cases.dart';

const first = WorkspaceViewerIdentity(userId: 'a', generation: 1);
const second = WorkspaceViewerIdentity(userId: 'b', generation: 3);
final inbox = notificationViewModelProvider;

class _BrokenStorage implements GotrueAsyncStorage {
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async =>
      throw StateError('storage unavailable');
}

class _Cleaner implements WorkspaceCacheCleaner {
  final cleared = <String>[];
  @override
  Future<void> clearLegacyCaches() async {}
  @override
  Future<void> clearViewerCaches(String id) async => cleared.add(id);
}

class _Unconfigured extends Fake implements PushSubscriptions {
  @override
  String? get current => 'a';
}

NotificationItem row(String user, String id) => NotificationItem(
  id: id,
  userId: user,
  title: id,
  dedupeKey: id,
  createdAt: '2026-01-01T00:00:00Z',
);

class Store extends Fake implements NotificationRepository {
  final writes = <String, Completer<void>>{};
  Completer<List<NotificationItem>>? delayed;
  int size = 1;
  int counts = 0;
  int pages = 0;
  Completer<int>? heldCount;
  bool fail = false;

  @override
  Future<int> unread(String user) async {
    counts++;
    return heldCount?.future ?? size;
  }

  @override
  Future<List<NotificationItem>> page(String user, NotificationItem? after) async {
    pages++;
    if (fail) throw const FormatException();
    final wait = delayed;
    if (wait != null) return wait.future;
    final remaining = after == null ? size : int.parse(after.id) - 1;
    return [
      for (var i = remaining; i > 0 && i > remaining - 100; i--)
        row(user, i.toString().padLeft(4, '0')),
    ];
  }

  @override
  Future<void> change(String user, String id, {required bool delete}) =>
      (writes[id] = Completer<void>()).future;
}

void main() {
  group('push', pushSessionCases);
  group('push timeout', pushTimeoutCases);
  WorkspaceViewerIdentity? viewer = first;
  late ProviderContainer container;
  late Store store;
  setUp(() {
    viewer = first;
    store = Store();
    sl.registerSingleton<NotificationRepository>(store);
    addTearDown(() => sl.unregister<NotificationRepository>());
    container = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWith((ref) => viewer),
    ]);
    addTearDown(container.dispose);
  });

  void switchTo(WorkspaceViewerIdentity? value) {
    viewer = value;
    expect(container.refresh(currentWorkspaceViewerProvider), value);
  }

  Future<void> loaded() {
    final done = Completer<void>();
    final sub = container.listen(inbox, (_, _) {
      if (!done.isCompleted) done.complete();
    });
    return done.future.timeout(const Duration(seconds: 2)).whenComplete(sub.close);
  }

  test('switch-users: interrupted local logout clears all listeners and pending writes', () async {
    final client = SupabaseClient(
      'https://fixture.invalid',
      'synthetic',
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: _BrokenStorage(),
      ),
      httpClient: MockClient((_) async => throw StateError('unexpected HTTP')),
    );
    addTearDown(client.dispose);
    var cleanups = 0;
    final auth = AuthRepository(client: client, onSignedOut: () async => cleanups++);
    final cleaner = _Cleaner();
    final scope = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      workspaceCacheCleanerProvider.overrideWithValue(cleaner),
    ]);
    addTearDown(scope.dispose);
    final events = <String?>[];
    final subscription = auth.authStateChanges.listen((s) => events.add(s.session?.user.id));
    addTearDown(subscription.cancel);
    scope.listen(currentWorkspaceViewerProvider, (_, _) {}, fireImmediately: true);
    Future<void> enter(String id) async {
      await client.auth.recoverSession(jsonEncode({
        'access_token': 'synthetic',
        'token_type': 'bearer',
        'user': {
          'id': id, 'app_metadata': {}, 'user_metadata': {},
          'aud': 'authenticated', 'created_at': '2026-01-01T00:00:00Z',
        },
      }));
      await scope.pump();
    }
    await enter('a');
    final before = scope.read(currentWorkspaceViewerProvider)!;
    store.size = 2;
    final model = scope.read(inbox.notifier);
    await model.loadNotifications();
    final pending = model.markAsRead('0001');
    expect(scope.read(notificationUnreadCountProvider), 1);
    expect(model.busy('0001'), isTrue);
    final result = await auth.signOut();
    await scope.pump();
    expect(result.when(success: (_) => false, failure: (_) => true), isTrue);
    expect(client.auth.currentUser, isNull);
    expect(cleanups, 1);
    expect(scope.read(currentWorkspaceViewerProvider), isNull);
    expect(scope.read(inbox), isEmpty);
    expect(scope.read(notificationUnreadCountProvider), 0);
    expect(model.busy('0001'), isFalse);
    expect(events.last, isNull);
    expect(cleaner.cleared, ['a']);
    expect((await auth.authStateChanges.first).session, isNull);
    await enter('a');
    expect(scope.read(currentWorkspaceViewerProvider)!.generation, greaterThan(before.generation));
    store.writes['0001']!.completeError(StateError('old session'));
    await pending;
    expect(model.failed, isFalse);
    await enter('b');
    final b = scope.read(currentWorkspaceViewerProvider);
    await expectLater(client.auth.recoverSession('{'), throwsFormatException);
    await scope.pump();
    expect(scope.read(currentWorkspaceViewerProvider), b);
    expect(events.last, 'b');
  });

  test('switch-users: count alone ignores late A after B and new A', () async {
    final old = store.heldCount = Completer<int>();
    expect(container.read(notificationUnreadCountProvider), 0);
    switchTo(second);
    store.heldCount = null;
    store.size = 8;
    expect(container.read(notificationUnreadCountProvider), 0);
    await container.pump();
    expect(container.read(notificationUnreadCountProvider), 8);
    switchTo(const WorkspaceViewerIdentity(userId: 'a', generation: 4));
    store.size = 3;
    expect(container.read(notificationUnreadCountProvider), 0);
    old.complete(90);
    await container.pump();
    expect(container.read(notificationUnreadCountProvider), 3);
    expect(store.counts, 3);
    expect(store.pages, 0);
  });

  test('switch-users: logout clears unread rows before B loads', () async {
    container.read(inbox);
    await loaded();
    expect(container.read(inbox).single.userId, 'a');
    expect(container.read(notificationUnreadCountProvider), 1);
    switchTo(null);
    expect(container.read(inbox), isEmpty);
    expect(container.read(notificationUnreadCountProvider), 0);
    switchTo(second);
    expect(container.read(inbox), isEmpty);
    await loaded();
    expect(container.read(inbox).single.userId, 'b');
  });

  test('invalid count retries and a delayed refresh cannot undo a read', () async {
    store.size = -1;
    final model = container.read(inbox.notifier);
    await loaded();
    expect(model.failed, isTrue);
    expect(container.read(notificationUnreadCountProvider), 0);
    expect(store.pages, 0);
    store.size = 2;
    await model.loadNotifications();
    expect(model.failed, isFalse);
    expect(container.read(notificationUnreadCountProvider), 2);
    final gate = store.heldCount = Completer<int>();
    final refresh = model.loadNotifications();
    final change = model.markAsRead('0002');
    expect(container.read(notificationUnreadCountProvider), 1);
    store.writes['0002']!.complete();
    await change;
    gate.complete(2);
    await refresh;
    expect(container.read(notificationUnreadCountProvider), 1);
    expect(container.read(inbox).first.isRead, isTrue);
    expect(store.pages, 1);
  });

  test('switch-users: A B A discards an old A page and failed delete', () async {
    final model = container.read(inbox.notifier);
    await loaded();
    final deletion = model.deleteNotification('0001');
    switchTo(second);
    expect(container.read(inbox), isEmpty);
    await loaded();
    switchTo(const WorkspaceViewerIdentity(userId: 'a', generation: 4));
    final gate = store.delayed = Completer<List<NotificationItem>>();
    expect(container.read(inbox), isEmpty);
    await container.pump();
    store.delayed = null;
    store.size = 0;
    await model.loadNotifications();
    gate.complete([row('a', 'obsolete')]);
    store.writes['0001']!.completeError(StateError('stale'));
    await deletion;
    await container.pump();
    expect(container.read(inbox), isEmpty);
    expect(model.failed, isFalse);
    expect(container.read(notificationUnreadCountProvider), 0);
  });

  test('switch-users: failed delete restores only its row across 1001 ties', () async {
    store.size = 1001;
    final model = container.read(inbox.notifier);
    await loaded();
    expect(container.read(inbox).map((n) => n.id).toSet(), hasLength(1001));
    final deletion = model.deleteNotification('0999');
    final read = model.markAsRead('1000');
    expect(container.read(notificationUnreadCountProvider), 999);
    store.writes['1000']!.complete();
    await read;
    store.writes['0999']!.completeError(StateError('missing'));
    await deletion;
    final rows = container.read(inbox);
    expect(rows[1].isRead, isTrue);
    expect(rows[2].id, '0999');
    expect(container.read(notificationUnreadCountProvider), 1000);
    expect(model.failed, isTrue);
  });

  test('switch-users: error and empty results both allow retry', () async {
    store.fail = true;
    final model = container.read(inbox.notifier);
    await loaded();
    expect(model.failed, isTrue);
    store.fail = false;
    store.size = 0;
    await model.loadNotifications();
    expect(container.read(inbox), isEmpty);
    expect(model.failed, isFalse);
    store.size = 1;
    await model.loadNotifications();
    expect(container.read(inbox).single.id, '0001');
  });

  testWidgets('접은 화면에서 알림을 밀어 지우는 줄이 가려지지 않는다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(466, 678);
    tester.view.padding = tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
    tester.platformDispatcher.textScaleFactorTestValue = 1.2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final push = PushNotificationHelper(_Unconfigured(), null);
    sl.registerSingleton<PushNotificationHelper>(push);
    try {
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: lightTheme, home: const NotificationScreen()),
      ));
      await tester.pumpAndSettle();
      expect(tester.getTopRight(find.byType(Dismissible)).dx, lessThanOrEqualTo(382));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await sl.unregister<PushNotificationHelper>();
      await push.dispose();
    }
  });

  testWidgets('switch-users: retry then remove visible badge with no SDK', (tester) async {
    final push = PushNotificationHelper(_Unconfigured(), null);
    sl.registerSingleton<PushNotificationHelper>(push);
    try {
      await push.viewerChanged('a');
      store.fail = true;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: lightTheme, home: const NotificationScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('이 휴대폰으로 알림을 받을 수'), findsOneWidget);
      store.fail = false;
      await tester.tap(find.textContaining('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('0001'), findsOneWidget);
      expect(find.text('미확인 1'), findsOneWidget);
      switchTo(null);
      await tester.pump();
      expect(find.text('0001'), findsNothing);
      expect(find.text('미확인 1'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await sl.unregister<PushNotificationHelper>();
      await push.dispose();
    }
  });
}
