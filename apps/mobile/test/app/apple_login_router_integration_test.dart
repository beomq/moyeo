import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/datasources/apple_profile_name_writer.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/presentation/auth/viewmodels/apple_login_viewmodel.dart';
import 'package:moyeo/presentation/auth/viewmodels/post_login_registrar.dart';

void main() {
  for (final method in _LoginMethodFixture.values) {
    testWidgets(
      '${method.name} waits for the session and redirects exactly once despite push failure',
      (tester) async {
        final repository = _RouterAuthRepository();
        final registrar = _ThrowingPostLoginRegistrar();
        final surface = await _pumpRouter(
          tester,
          repository: repository,
          registrar: registrar,
        );
        addTearDown(() async {
          surface.router.dispose();
          await repository.close();
        });

        expect(
          surface.router.routeInformationProvider.value.uri.path,
          '/login',
        );
        expect(find.text('trips-route'), findsNothing);

        await tester.tap(find.byKey(Key(method.name)));
        await tester.pumpAndSettle();

        expect(repository.callsFor(method), 1);
        expect(registrar.calls, 1);
        expect(
          surface.router.routeInformationProvider.value.uri.path,
          '/login',
        );
        expect(find.text('trips-route'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);

        repository.publishSignedIn();
        await tester.pumpAndSettle();

        expect(
          surface.router.routeInformationProvider.value.uri.path,
          '/trips',
        );
        expect(find.text('trips-route'), findsOneWidget);
        expect(surface.tripBuilds, 1);

        repository.publishSignedIn();
        await tester.pump();

        expect(
          surface.router.routeInformationProvider.value.uri.path,
          '/trips',
        );
        expect(surface.tripBuilds, 1);
        expect(registrar.calls, 1);
      },
    );
  }

  testWidgets('Apple cancellation stays idle with no feedback or route', (
    tester,
  ) async {
    final repository = _RouterAuthRepository(
      appleResult: const AppleAuthenticationCancelled(),
    );
    final registrar = _ThrowingPostLoginRegistrar();
    final surface = await _pumpRouter(
      tester,
      repository: repository,
      registrar: registrar,
    );
    addTearDown(() async {
      surface.router.dispose();
      await repository.close();
    });

    await tester.tap(find.byKey(const Key('apple')));
    await tester.pumpAndSettle();

    expect(repository.appleCalls, 1);
    expect(registrar.calls, 0);
    expect(surface.router.routeInformationProvider.value.uri.path, '/login');
    expect(find.text('Apple로 계속하기'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('trips-route'), findsNothing);
  });

  testWidgets(
    'a late Apple completion cannot add a second auth-stream redirect',
    (tester) async {
      final appleResult = Completer<AppleAuthenticationResult>();
      final repository = _RouterAuthRepository(
        appleHandler: () => appleResult.future,
      );
      final registrar = _ThrowingPostLoginRegistrar();
      final surface = await _pumpRouter(
        tester,
        repository: repository,
        registrar: registrar,
      );
      addTearDown(() async {
        surface.router.dispose();
        await repository.close();
      });

      await tester.tap(find.byKey(const Key('apple')));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      repository.publishSignedIn();
      await tester.pumpAndSettle();
      expect(surface.router.routeInformationProvider.value.uri.path, '/trips');
      expect(surface.tripBuilds, 1);

      appleResult.complete(
        const AppleAuthenticated(
          userId: 'router-user',
          profileNameOutcome: AppleProfileNameWriteOutcome.skippedNoAppleName,
        ),
      );
      await tester.pumpAndSettle();

      expect(surface.router.routeInformationProvider.value.uri.path, '/trips');
      expect(surface.tripBuilds, 1);
      expect(registrar.calls, 1);
      expect(find.byType(SnackBar), findsNothing);
    },
  );
}

enum _LoginMethodFixture { apple, kakao, google }

class _RouterSurface {
  _RouterSurface({required this.router});

  final GoRouter router;
  int tripBuilds = 0;
}

Future<_RouterSurface> _pumpRouter(
  WidgetTester tester, {
  required _RouterAuthRepository repository,
  required PostLoginRegistrar registrar,
}) async {
  late final _RouterSurface surface;
  final router = buildAppRouter(
    repository,
    pendingInviteStore: _EmptyPendingInviteStore(),
    tripsBuilder: (context) {
      surface.tripBuilds += 1;
      return const Scaffold(body: Text('trips-route'));
    },
  );
  surface = _RouterSurface(router: router);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repository),
        postLoginRegistrarProvider.overrideWithValue(registrar),
        appleLoginAvailabilityProvider.overrideWithValue(
          const _AvailableOnIOS(),
        ),
      ],
      child: MaterialApp.router(theme: lightTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return surface;
}

class _EmptyPendingInviteStore implements PendingInviteStore {
  @override
  String? get token => null;

  @override
  Future<Result<bool, Exception>> clear() async => const Result.success(true);

  @override
  Future<Result<bool, Exception>> clearIfMatches(String token) async =>
      const Result.success(false);

  @override
  Future<Result<bool, Exception>> remember(String token) async =>
      const Result.success(true);
}

class _AvailableOnIOS implements AppleLoginAvailability {
  const _AvailableOnIOS();

  @override
  bool get isAvailable => true;
}

class _ThrowingPostLoginRegistrar implements PostLoginRegistrar {
  int calls = 0;

  @override
  Future<void> register() async {
    calls += 1;
    throw StateError('synthetic push registration failure');
  }
}

class _RouterAuthRepository extends AuthRepository {
  _RouterAuthRepository({
    this.appleResult = const AppleAuthenticated(
      userId: 'router-user',
      profileNameOutcome: AppleProfileNameWriteOutcome.skippedNoAppleName,
    ),
    this.appleHandler,
  }) : super(
         client: SupabaseClient(
           'https://router-fixture.invalid',
           'router-fixture-key',
           authOptions: const AuthClientOptions(autoRefreshToken: false),
         ),
       );

  final AppleAuthenticationResult appleResult;
  final Future<AppleAuthenticationResult> Function()? appleHandler;
  final _authEvents = StreamController<AuthState>.broadcast(sync: true);
  Session? _session;

  int appleCalls = 0;
  int googleCalls = 0;
  int kakaoCalls = 0;

  @override
  Stream<AuthState> get authStateChanges => _authEvents.stream;

  @override
  Session? get currentSession => _session;

  @override
  User? get currentUser => _session?.user;

  @override
  Future<AppleAuthenticationResult> signInWithApple() async {
    appleCalls += 1;
    return appleHandler?.call() ?? appleResult;
  }

  @override
  Future<Result<bool, Exception>> signInWithGoogle() async {
    googleCalls += 1;
    _establishSession();
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> signInWithKakao() async {
    kakaoCalls += 1;
    _establishSession();
    return const Result.success(true);
  }

  int callsFor(_LoginMethodFixture method) => switch (method) {
    _LoginMethodFixture.apple => appleCalls,
    _LoginMethodFixture.kakao => kakaoCalls,
    _LoginMethodFixture.google => googleCalls,
  };

  void _establishSession() {
    _session ??= Session(
      accessToken: 'fixture',
      tokenType: 'bearer',
      user: const User(
        id: 'router-user',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      ),
    );
  }

  void publishSignedIn() {
    _establishSession();
    _authEvents.add(AuthState(AuthChangeEvent.signedIn, _session));
  }

  Future<void> close() => _authEvents.close();
}
