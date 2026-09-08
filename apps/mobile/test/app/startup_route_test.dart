import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('startup does not render a second Flutter splash', (
    tester,
  ) async {
    // Given a signed-out app after the native launch screen has finished
    final repository = _SignedOutAuthRepository();
    addTearDown(repository.dispose);
    final router = buildAppRouter(
      repository,
      pendingInviteStore: _EmptyPendingInviteStore(),
      loginBuilder: (_) => const Scaffold(body: Text('login-route')),
    );
    addTearDown(router.dispose);

    // When Flutter renders its first route
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();

    // Then it goes directly to login instead of showing another branded splash
    expect(find.text('login-route'), findsOneWidget);
    expect(find.text('메이트와 함께하는 스마트한 여행'), findsNothing);
  });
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

class _SignedOutAuthRepository extends AuthRepository {
  _SignedOutAuthRepository()
    : super(
        client: SupabaseClient(
          'https://startup-fixture.invalid',
          'startup-fixture-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final _events = StreamController<AuthState>.broadcast(sync: true);

  @override
  Stream<AuthState> get authStateChanges => _events.stream;

  @override
  Session? get currentSession => null;

  void dispose() => _events.close();
}
