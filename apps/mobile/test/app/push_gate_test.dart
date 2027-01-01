import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/app/push_gate.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/push_inbox.dart';
import 'package:moyeo/core/util/push_installation.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/notification_repository.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _trip = '60000000-0000-4000-8000-000000000101';
const _other = '60000000-0000-4000-8000-000000000102';
const _viewer = WorkspaceViewerIdentity(userId: 'me', generation: 1);

class _Inbox implements PushInbox {
  PushNotice? first;
  final pressing = StreamController<PushNotice>.broadcast(sync: true);
  final arriving = StreamController<PushNotice>.broadcast(sync: true);

  @override
  Future<PushNotice?> launch() async => first;
  @override
  Stream<PushNotice> get pressed => pressing.stream;
  @override
  Stream<PushNotice> get arrived => arriving.stream;
}

class _Device implements PushDevice {
  PushPermission allowed = PushPermission.granted;
  int asked = 0;

  @override
  Stream<String> get changes => const Stream.empty();
  @override
  Future<PushPermission> permission() async => allowed;
  @override
  Future<PushPermission> ask() async {
    asked++;
    return allowed = PushPermission.granted;
  }

  @override
  Future<void> openSettings() async {}
  @override
  Future<bool> ready() async => true;
  @override
  Future<String?> token() async => 'phone';
  @override
  Future<void> discard() async {}
}

class _Subscriptions extends Fake implements PushSubscriptions {
  final claims = <String>[];
  @override
  String? get current => 'me';
  @override
  Future<bool> claim(String user, String endpoint) async {
    claims.add(endpoint);
    return true;
  }
}

class _Notices extends Fake implements NotificationRepository {
  final read = <String>[];
  int counts = 0;

  @override
  Future<int> unread(String user) async {
    counts++;
    return 0;
  }

  @override
  Future<void> change(String user, String id, {required bool delete}) async {
    expect(delete, isFalse);
    read.add('$user $id');
  }
}

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  _Workspace(this.members);
  final int members;

  @override
  TripWorkspaceState build(String tripId) => TripWorkspaceState.success(
    TripWorkspace(
      trip: Trip(
        id: tripId,
        title: '도쿄',
        startDate: '2026-01-01',
        endDate: '2026-01-02',
        description: '{}',
        baseCurrency: 'KRW',
      ),
      members: [
        for (var i = 0; i < members; i++)
          TripMember(
            id: '$i',
            name: '멤버 $i',
            role: 'editor',
            status: 'accepted',
          ),
      ],
      places: const [],
      schedules: const [],
      expenses: const [],
      photos: const [],
      scheduleVotes: const [],
      shoppingItems: const [],
    ),
  );
}

void main() {
  late _Inbox inbox;
  late _Device device;
  late _Subscriptions subscriptions;
  late _Notices notices;
  late GoRouter router;
  PushNotificationHelper? made;
  // Made inside the test: its queue has to run on the clock of the test.
  PushNotificationHelper phone() =>
      made ??= PushNotificationHelper(subscriptions, device);

  setUp(() {
    made = null;
    SharedPreferences.setMockInitialValues({});
    inbox = _Inbox();
    device = _Device();
    subscriptions = _Subscriptions();
    notices = _Notices();
    sl.registerSingleton<NotificationRepository>(notices);
    addTearDown(() => sl.unregister<NotificationRepository>());
  });

  Future<void> pump(
    WidgetTester tester, {
    int members = 2,
    WorkspaceViewerIdentity? viewer = _viewer,
  }) async {
    GoRoute page(String path, [List<RouteBase> routes = const []]) => GoRoute(
      path: path,
      routes: routes,
      builder:
          (context, state) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ref.watch(notificationUnreadCountProvider);
                final query =
                    state.uri.path == state.matchedLocation
                        ? state.uri.query
                        : '';
                return Text(
                  '${state.matchedLocation}${query.isEmpty ? '' : '?$query'}',
                );
              },
            ),
          ),
    );
    router = GoRouter(
      initialLocation: '/trips',
      routes: [
        page('/trips', [
          page(':tripId', [page('expense/add')]),
        ]),
        page('/notifications'),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentWorkspaceViewerProvider.overrideWithValue(viewer),
          currentUserTripWorkspaceProvider.overrideWith(
            () => _Workspace(members),
          ),
        ],
        child: MaterialApp.router(
          theme: lightTheme,
          routerConfig: router,
          builder:
              (context, child) => PushGate(
                router: router,
                push: phone(),
                inbox: inbox,
                child: child!,
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTrip(WidgetTester tester) async {
    router.go('/trips/$_trip');
    await tester.pumpAndSettle();
  }

  PushNotice notice(String url, {String? id = 'n1', String to = 'me'}) =>
      PushNotice(
        id: id,
        recipient: to,
        body: '하나님이 여행에 참여했어요.',
        url: url,
      );

  group('a press', () {
    testWidgets('that started the app opens its trip over the list', (
      tester,
    ) async {
      inbox.first = notice('/trips/$_trip?tab=expenses');
      await pump(tester);
      expect(find.text('/trips/$_trip?tab=expenses'), findsOneWidget);
      expect(notices.read, ['me n1']);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('/trips'), findsOneWidget);
    });

    testWidgets('from the background keeps a half-written expense', (
      tester,
    ) async {
      await pump(tester);
      router.go('/trips/$_trip/expense/add');
      await tester.pumpAndSettle();
      inbox.pressing.add(notice('/trips/$_other'));
      await tester.pumpAndSettle();
      expect(find.text('/trips/$_other'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('/trips/$_trip/expense/add'), findsOneWidget);
    });

    testWidgets('about the trip on screen turns it instead of stacking it', (
      tester,
    ) async {
      await pump(tester);
      router.go('/trips/$_trip');
      await tester.pumpAndSettle();
      inbox.pressing.add(notice('/trips/$_trip?tab=expenses'));
      await tester.pumpAndSettle();
      expect(find.text('/trips/$_trip?tab=expenses'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(router.routerDelegate.state.matchedLocation, '/trips');
    });

    testWidgets('opens nothing for somebody signed out', (tester) async {
      await pump(tester, viewer: null);
      inbox.pressing.add(notice('/trips/$_trip'));
      await tester.pumpAndSettle();
      expect(find.text('/trips'), findsOneWidget);
      expect(notices.read, isEmpty);
    });
  });

  testWidgets('one that arrives in the open app is told once and waits', (
    tester,
  ) async {
    await pump(tester);
    final before = notices.counts;
    inbox.arriving.add(notice('/trips/$_trip'));
    await tester.pumpAndSettle();
    expect(find.text('/trips'), findsOneWidget);
    expect(find.text('하나님이 여행에 참여했어요.'), findsOneWidget);
    expect(notices.counts, before + 1);
    expect(notices.read, isEmpty);
    await tester.tap(find.text('보기'));
    await tester.pumpAndSettle();
    expect(find.text('/trips/$_trip'), findsOneWidget);
    expect(notices.read, ['me n1']);
  });

  testWidgets('a late one for the account that was here before stays unseen', (
    tester,
  ) async {
    await pump(tester);
    final before = notices.counts;
    inbox.arriving.add(notice('/trips/$_trip', to: 'earlier'));
    inbox.pressing.add(notice('/trips/$_trip', to: 'earlier'));
    await tester.pumpAndSettle();
    expect(find.text('/trips'), findsOneWidget);
    expect(find.text('하나님이 여행에 참여했어요.'), findsNothing);
    expect(notices.counts, before);
    expect(notices.read, isEmpty);
  });

  testWidgets('the notice in the open app goes away by itself', (tester) async {
    await pump(tester);
    inbox.arriving.add(notice('/trips/$_trip'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('보기'), findsNothing);
  });

  group('the offer', () {
    setUp(() => device.allowed = PushPermission.canAsk);

    testWidgets('waits for a trip with others, then the system is asked', (
      tester,
    ) async {
      await pump(tester);
      await phone().viewerChanged('me');
      await tester.pumpAndSettle();
      expect(find.text('알림 받기'), findsNothing);
      await openTrip(tester);
      expect(device.asked, 0);
      await tester.tap(find.text('알림 받기'));
      await tester.pumpAndSettle();
      expect(device.asked, 1);
      expect(subscriptions.claims, ['phone']);
    });

    testWidgets('is made once, whatever the answer', (tester) async {
      await pump(tester);
      await phone().viewerChanged('me');
      await openTrip(tester);
      await tester.tap(find.text('나중에'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(tester);
      await openTrip(tester);
      expect(find.text('알림 받기'), findsNothing);
      expect(device.asked, 0);
    });

    testWidgets('survives what else happens before it is on screen', (
      tester,
    ) async {
      await pump(tester);
      await phone().viewerChanged('me');
      router.go('/trips/$_trip');
      await tester.pump();
      router.refresh();
      await tester.pumpAndSettle();
      expect(find.text('알림 받기'), findsOneWidget);
    });

    testWidgets('is not made to somebody alone in his trip', (tester) async {
      await pump(tester, members: 1);
      await phone().viewerChanged('me');
      await openTrip(tester);
      expect(find.text('알림 받기'), findsNothing);
    });
  });

  test('an address that is not one of ours leads to the list', () {
    String opened(Object? url) =>
        PushNotice.received(
          RemoteMessage(data: {if (url != null) 'url': url}),
        ).url;
    expect(opened('/trips/$_trip'), '/trips/$_trip');
    expect(opened('/trips/$_trip?tab=expenses'), '/trips/$_trip?tab=expenses');
    for (final url in [
      null,
      'https://attacker.example',
      '//attacker.example',
      '/trips/$_trip/expense/add',
      '/login',
    ]) {
      expect(opened(url), '/notifications');
    }
  });
}
