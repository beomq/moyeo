import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/invites/screens/invite_acceptance_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const token = 'abcdefghijklmnopqrstuv';
  final session = Session(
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

  test('successful acceptance clears the pending invite', () async {
    final store = _PendingStore(token);
    final repository = _InviteRepository(
      result: const Result.success('trip-1'),
    );
    final container = ProviderContainer(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repository),
        pendingInviteStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(() {
      container.dispose();
      repository.dispose();
    });

    final result = await container
        .read(inviteAcceptorProvider)
        .accept(token, session);

    expect(_success(result), 'trip-1');
    expect(store.token, isNull);
    expect(store.clearCalls, 1);
  });

  test('acceptance A cannot clear a newer pending invite B', () async {
    const tokenB = 'ABCDEFGHIJKLMNOPQRSTUV';
    final store = _PendingStore(token);
    final acceptanceA = Completer<Result<String, Exception>>();
    final repository = _InviteRepository.deferred(acceptanceA.future);
    final container = ProviderContainer(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repository),
        pendingInviteStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(() {
      container.dispose();
      repository.dispose();
    });

    final acceptingA = container
        .read(inviteAcceptorProvider)
        .accept(token, session);
    await repository.acceptStarted.future.timeout(const Duration(seconds: 1));
    await store.remember(tokenB);
    acceptanceA.complete(const Result.success('trip-a'));
    await acceptingA;

    expect(store.token, tokenB);
    expect(store.clearCalls, 0);
  });

  test('failed acceptance keeps the pending invite for retry', () async {
    final store = _PendingStore(token);
    final repository = _InviteRepository(
      result: Result.failure(Exception('synthetic failure')),
    );
    final container = ProviderContainer(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repository),
        pendingInviteStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(() {
      container.dispose();
      repository.dispose();
    });

    await container.read(inviteAcceptorProvider).accept(token, session);

    expect(store.token, token);
    expect(store.clearCalls, 0);
  });
}

String _success(Result<String, Exception> result) {
  late String value;
  result.when(
    success: (data) => value = data,
    failure: (error) => fail('$error'),
  );
  return value;
}

class _InviteRepository extends TripRepository {
  factory _InviteRepository({required Result<String, Exception> result}) =>
      _InviteRepository._((_) async => result, _newClient());

  factory _InviteRepository.deferred(
    Future<Result<String, Exception>> result,
  ) => _InviteRepository._((_) => result, _newClient());

  _InviteRepository._(this._accept, SupabaseClient client)
    : _client = client,
      super(client: client);

  final SupabaseClient _client;
  final Future<Result<String, Exception>> Function(String token) _accept;
  final acceptStarted = Completer<void>();

  @override
  Future<Result<String, Exception>> acceptInviteLink(
    String token,
    Session session,
  ) {
    acceptStarted.complete();
    return _accept(token);
  }

  void dispose() => _client.dispose();

  static SupabaseClient _newClient() => SupabaseClient(
    'https://fixture.invalid',
    'fixture-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
}

class _PendingStore implements PendingInviteStore {
  _PendingStore(this.token);

  @override
  String? token;
  int clearCalls = 0;

  @override
  Future<Result<bool, Exception>> clear() async {
    clearCalls += 1;
    token = null;
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> clearIfMatches(String expectedToken) async {
    if (token != expectedToken) return const Result.success(false);
    clearCalls += 1;
    token = null;
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> remember(String token) async {
    this.token = token;
    return const Result.success(true);
  }
}
