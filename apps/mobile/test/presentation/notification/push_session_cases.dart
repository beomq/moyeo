import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/push_installation.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Device implements PushDevice {
  final events = StreamController<String>(sync: true);
  bool available = true;
  PushPermission allowed = PushPermission.granted;
  PushPermission answer = PushPermission.granted;
  int asked = 0;
  Completer<void>? slow;
  bool failDiscard = false;
  String value = 'local';
  String replacement = 'next';
  Completer<String?>? delayed;
  final started = Completer<void>();

  @override
  Stream<String> get changes => events.stream;
  @override
  Future<PushPermission> permission() async {
    await slow?.future;
    return allowed;
  }

  @override
  Future<PushPermission> ask() async {
    asked++;
    return allowed = answer;
  }

  @override
  Future<void> openSettings() async => allowed = PushPermission.granted;
  @override
  Future<bool> ready() async => available;
  @override
  Future<String?> token() async {
    if (!started.isCompleted) started.complete();
    return delayed?.future ?? value;
  }

  @override
  Future<void> discard() async {
    if (failDiscard) throw StateError('os');
    value = replacement;
  }
}

class _Bindings extends Fake implements PushSubscriptions {
  final rows = {'other-device': 'a'};
  final claims = <String>[];
  final releases = <String>[];
  @override
  String? current = 'a';
  final entered = Completer<void>();
  Completer<void>? delay;
  bool offline = false;

  @override
  Future<bool> claim(String user, String endpoint) async {
    claims.add(endpoint);
    if (!entered.isCompleted) entered.complete();
    await delay?.future;
    return rows.putIfAbsent(endpoint, () => user) == user;
  }

  @override
  Future<void> release(String user, String endpoint) async {
    if (current != user) throw StateError('wrong owner');
    releases.add(endpoint);
    if (offline) throw StateError('offline');
    if (rows[endpoint] == user) rows.remove(endpoint);
  }
}

class _OneShotDevice extends _Device {
  @override
  Stream<String> get changes => const Stream.empty();
}

void pushTimeoutCases() {
  testWidgets('a phone that answers late about its permission is still asked', (
    tester,
  ) async {
    final device = _OneShotDevice()..allowed = PushPermission.canAsk;
    final push = PushNotificationHelper(_Bindings(), device);
    final gate = device.slow = Completer<void>();
    final login = push.viewerChanged('a');
    await tester.pump(const Duration(seconds: 20));
    expect(push.status.value, PushStatus.idle);
    gate.complete();
    await login;
    expect(push.status.value, PushStatus.notAsked);
    await push.dispose();
  });

  testWidgets('signing out does not wait for that answer', (tester) async {
    final store = _Bindings();
    final device = _OneShotDevice();
    final push = PushNotificationHelper(store, device);
    final gate = device.slow = Completer<void>();
    final login = push.viewerChanged('a');
    await tester.pump();
    var signedOut = false;
    unawaited(push.beforeSignOut('a').then((_) => signedOut = true));
    await tester.pump();
    expect(signedOut, isTrue);
    gate.complete();
    await login;
    expect(store.claims, isEmpty);
    await push.dispose();
  });

  testWidgets('late-token: late commit stays quarantined until owner rechecks', (tester) async {
    // No refresh events: only the outstanding HTTP request can install A.
    final store = _Bindings();
    final device = _OneShotDevice();
    final push = PushNotificationHelper(store, device);
    final gate = store.delay = Completer<void>();
    try {
      final registering = push.viewerChanged('a');
      await tester.pump();
      expect(store.entered.isCompleted, isTrue);
      var signedOut = false;
      final logout = push.beforeSignOut('a').then((_) => signedOut = true);
      await tester.pump(const Duration(seconds: 6));
      expect(signedOut, isTrue);
      await registering;
      await logout;
      store.current = null;
      push.signOutFinished();
      expect(store.rows, {'other-device': 'a'});
      expect(push.status.value, PushStatus.releaseUnconfirmed);
      store.current = 'b';
      store.delay = null;
      device.value = device.replacement = 'local';
      await push.viewerChanged('b');
      expect(store.claims, ['local']);
      gate.complete();
      await tester.pump();
      expect(store.rows['local'], 'a');
      device.value = 'fresh';
      await push.registerOnLogin();
      expect(store.rows['fresh'], 'b');
      expect(push.status.value, PushStatus.releaseUnconfirmed);
      expect(store.releases, ['local']);
      await push.beforeSignOut('b');
      store.current = null;
      push.signOutFinished();
      store.current = 'a';
      device.value = 'new-a';
      await push.viewerChanged('a');
      expect(store.rows, {'other-device': 'a', 'new-a': 'a'});
      expect(push.status.value, PushStatus.active);
    } finally {
      if (!gate.isCompleted) gate.complete();
      await tester.pump();
      await push.dispose();
    }
  });
}

void pushSessionCases() {
  late _Bindings store;
  late _Device device;
  late PushNotificationHelper push;
  setUp(() {
    device = _Device();
    store = _Bindings();
    push = PushNotificationHelper(store, device);
    addTearDown(device.events.close);
    addTearDown(push.dispose);
  });

  test('signing in never asks: the phone is registered once the person says yes', () async {
    device.allowed = PushPermission.canAsk;
    await push.viewerChanged('a');
    await push.registerOnLogin();
    expect(device.asked, 0);
    expect(store.claims, isEmpty);
    expect(push.status.value, PushStatus.notAsked);
    await push.ask();
    expect(device.asked, 1);
    expect(store.rows['local'], 'a');
    expect(push.status.value, PushStatus.active);
  });

  test('a refusal is told apart and ends when the phone settings allow it', () async {
    device
      ..allowed = PushPermission.canAsk
      ..answer = PushPermission.refused;
    await push.viewerChanged('a');
    await push.ask();
    expect(store.claims, isEmpty);
    expect(push.status.value, PushStatus.refused);
    await push.openSettings();
    await push.registerOnLogin();
    expect(device.asked, 1);
    expect(store.rows['local'], 'a');
    expect(push.status.value, PushStatus.active);
  });

  test('late-token: logout drains pending claim and ignores refresh', () async {
    final gate = store.delay = Completer<void>();
    final registering = push.viewerChanged('a');
    await store.entered.future;
    final logout = push.beforeSignOut('a');
    device.events.add('stale');
    gate.complete();
    await Future.wait([registering, logout]);
    expect(store.rows, {'other-device': 'a'});
    expect(device.value, 'next');
    store.current = null;
    push.signOutFinished();
    store.current = 'b';
    await push.viewerChanged('b');
    expect(store.rows, {'other-device': 'a', 'next': 'b'});
  });

  test('late-token: canceled login cannot register after delayed SDK reply', () async {
    final gate = device.delayed = Completer<String?>();
    final login = push.viewerChanged('a');
    await device.started.future;
    store.current = null;
    final cancelled = push.viewerChanged(null);
    gate.complete('local');
    await Future.wait([login, cancelled]);
    expect(store.rows, {'other-device': 'a'});
    expect(device.value, 'next');
  });

  test('late-token: same endpoint refused until a fresh token exists', () async {
    store.rows['local'] = 'b';
    device.replacement = 'local';
    await push.viewerChanged('a');
    expect(push.status.value, PushStatus.unavailable);
    expect(store.rows, {'other-device': 'a', 'local': 'b'});
    device.value = 'fresh';
    await push.registerOnLogin();
    expect(store.rows, {'other-device': 'a', 'local': 'b', 'fresh': 'a'});
    expect(push.status.value, PushStatus.active);
  });

  test('late-token: unavailable SDK and APNs delay recover without duplicate listeners', () async {
    final missing = PushNotificationHelper(store, null);
    addTearDown(missing.dispose);
    await missing.viewerChanged('a');
    expect(missing.status.value, PushStatus.unavailable);
    device.available = false;
    await push.viewerChanged('a');
    expect(store.rows, {'other-device': 'a'});
    device.available = true;
    await push.registerOnLogin();
    expect(store.rows['local'], 'a');
    device.value = 'rotated';
    final completed = Completer<void>();
    store.delay = completed;
    device.events.add('local');
    completed.complete();
    await push.registerOnLogin();
    expect(store.rows, {'other-device': 'a', 'rotated': 'a'});
    expect(push.status.value, PushStatus.active);
  });

  for (final (failDiscard, remoteError) in [(true, false), (false, false), (false, true)]) {
    test('late-token: offline release, OS error=$failDiscard, logout error=$remoteError', () async {
      final client = SupabaseClient(
        'https://fixture.invalid',
        'synthetic',
        httpClient: MockClient((_) async => remoteError
            ? http.Response('{"message":"synthetic"}', 400)
            : http.Response('', 204)),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      await client.auth.recoverSession(jsonEncode({
        'access_token': 'synthetic',
        'token_type': 'bearer',
        'user': {
          'id': 'a',
          'app_metadata': {},
          'user_metadata': {},
          'aud': 'authenticated',
          'created_at': '2026-01-01T00:00:00Z',
        },
      }));
      var cleaned = false;
      final repo = AuthRepository(
        client: client,
        push: push,
        onSignedOut: () async {
          cleaned = true;
          store.current = null;
        },
      );
      await push.viewerChanged('a');
      store.offline = true;
      device.failDiscard = failDiscard;
      final result = await repo.signOut();
      expect(result.when(success: (ok) => ok, failure: (_) => false), !remoteError);
      expect(client.auth.currentUser, isNull);
      expect(cleaned, isTrue);
      expect(push.status.value, PushStatus.releaseUnconfirmed);
      expect(device.value, failDiscard ? 'local' : 'next');
      expect(store.rows['local'], 'a');
    });
  }
}
