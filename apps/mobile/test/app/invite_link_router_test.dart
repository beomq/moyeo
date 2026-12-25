import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/invites/screens/invite_acceptance_screen.dart';

void main() {
  testWidgets('preserves a native invite across login and accepts it once', (
    tester,
  ) async {
    // Given
    const token = 'abcdefghijklmnopqrstuv';
    final repository = _InviteRouterAuthRepository();
    final acceptor = _RecordingInviteAcceptor();
    final pendingStore = _MemoryPendingInviteStore();
    final router = buildAppRouter(
      repository,
      pendingInviteStore: pendingStore,
      loginBuilder: (_) => const Scaffold(body: Text('login-route')),
      tripsBuilder: (_) => const Scaffold(body: Text('trips-route')),
    );
    addTearDown(() async {
      router.dispose();
      await repository.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inviteAcceptorProvider.overrideWithValue(acceptor)],
        child: MaterialApp.router(theme: lightTheme, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // When
    router.go('/invite/$token');
    await tester.pumpAndSettle();

    // Then
    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(
      router.routeInformationProvider.value.uri.queryParameters['next'],
      '/invite/$token',
    );
    expect(acceptor.tokens, isEmpty);
    expect(pendingStore.token, token);

    // When
    repository.publishSignedIn();
    await tester.pumpAndSettle();

    // Then
    expect(router.routeInformationProvider.value.uri.path, '/invite/$token');
    expect(acceptor.tokens, [token]);
  });

  testWidgets('persisted invite is resumed after login on a later launch', (
    tester,
  ) async {
    const token = 'abcdefghijklmnopqrstuv';
    final repository = _InviteRouterAuthRepository();
    final acceptor = _RecordingInviteAcceptor();
    final pendingStore = _MemoryPendingInviteStore(token: token);
    final router = buildAppRouter(
      repository,
      pendingInviteStore: pendingStore,
      loginBuilder: (_) => const Scaffold(body: Text('login-route')),
      tripsBuilder: (_) => const Scaffold(body: Text('trips-route')),
    );
    addTearDown(() async {
      router.dispose();
      await repository.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inviteAcceptorProvider.overrideWithValue(acceptor)],
        child: MaterialApp.router(theme: lightTheme, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(pendingStore.token, token);
    expect(acceptor.tokens, isEmpty);

    repository.publishSignedIn();
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.path, '/invite/$token');
    expect(acceptor.tokens, [token]);
  });

  for (final refusal in ['invite_unavailable', 'invite_email_mismatch']) {
    testWidgets('$refusal drops the stored invite and leads to the trips', (
      tester,
    ) async {
      final pendingStore = _MemoryPendingInviteStore(token: _token);
      var router = await _pumpSignedIn(
        tester,
        pendingStore,
        (request) async => http.Response(
          '{"code":"P0001","message":"$refusal"}',
          400,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      );

      expect(router.routeInformationProvider.value.uri.path, '/invite/$_token');
      expect(find.textContaining(refusal), findsNothing);
      expect(find.text('다시 시도'), findsNothing);
      expect(pendingStore.token, isNull);

      await tester.tap(find.text('내 여행으로 이동'));
      await tester.pumpAndSettle();
      expect(find.text('trips-route'), findsOneWidget);

      // The next launch must not come back to the dead link.
      router = await _pumpSignedIn(
        tester,
        pendingStore,
        (request) async => fail('asked again: ${request.url}'),
      );
      expect(router.routeInformationProvider.value.uri.path, '/trips');
    });
  }

  testWidgets('an invite that failed for want of a network stays', (
    tester,
  ) async {
    final pendingStore = _MemoryPendingInviteStore(token: _token);
    var calls = 0;
    await _pumpSignedIn(tester, pendingStore, (request) async {
      calls++;
      throw http.ClientException('offline', request.url);
    });

    expect(pendingStore.token, _token);
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(pendingStore.token, _token);
  });
}

const _token = 'abcdefghijklmnopqrstuv';

Future<GoRouter> _pumpSignedIn(
  WidgetTester tester,
  PendingInviteStore pendingStore,
  Future<http.Response> Function(http.Request) reply,
) async {
  final auth = _InviteRouterAuthRepository()..publishSignedIn();
  final client = SupabaseClient(
    'https://invite-router.invalid',
    'invite-router-fixture-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient(reply),
  );
  final router = buildAppRouter(
    auth,
    pendingInviteStore: pendingStore,
    loginBuilder: (_) => const Scaffold(body: Text('login-route')),
    tripsBuilder: (_) => const Scaffold(body: Text('trips-route')),
  );
  addTearDown(() async {
    router.dispose();
    await auth.close();
    // Not awaited: its isolate answers outside the fake clock of the test.
    unawaited(client.dispose());
  });
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        pendingInviteStoreProvider.overrideWithValue(pendingStore),
        tripRepositoryProvider.overrideWithValue(TripRepository(client: client)),
      ],
      child: MaterialApp.router(theme: lightTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

class _MemoryPendingInviteStore implements PendingInviteStore {
  _MemoryPendingInviteStore({this.token});

  @override
  String? token;

  @override
  Future<Result<bool, Exception>> clear() async {
    token = null;
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> clearIfMatches(String expectedToken) async {
    if (token != expectedToken) return const Result.success(false);
    token = null;
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> remember(String token) async {
    this.token = token;
    return const Result.success(true);
  }
}

class _RecordingInviteAcceptor implements InviteAcceptor {
  final List<String> tokens = [];

  @override
  Future<Result<String, Exception>> accept(String token) async {
    tokens.add(token);
    return Result.failure(Exception('synthetic invitation failure'));
  }
}

class _InviteRouterAuthRepository extends AuthRepository {
  _InviteRouterAuthRepository()
    : super(
        client: SupabaseClient(
          'https://invite-router.invalid',
          'invite-router-fixture-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final _events = StreamController<AuthState>.broadcast(sync: true);
  Session? _session;

  @override
  Stream<AuthState> get authStateChanges => _events.stream;

  @override
  Session? get currentSession => _session;

  void publishSignedIn() {
    _session = Session(
      accessToken: 'fixture',
      tokenType: 'bearer',
      user: const User(
        id: 'invite-user',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      ),
    );
    _events.add(AuthState(AuthChangeEvent.signedIn, _session));
  }

  Future<void> close() => _events.close();
}
