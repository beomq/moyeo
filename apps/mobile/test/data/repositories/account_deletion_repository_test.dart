import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/repositories/account_deletion_repository.dart';

void main() {
  test('unrecognized or malformed replies never authorize local cleanup', () async {
    for (final response in [null, [], {'status': 'unknown'}, {'status': 'completed', 'extra': true}]) {
      final result = await AccountDeletionRepository(
        client: _FakeAccountDeletionClient(lifecycleResponse: response),
      ).eraseAccount();
      expect(result.when(success: (value) => value, failure: (_) => null), AccountErasureOutcome.failed);
    }
  });
  test('a different viewer cannot inherit an ownership or erasure reply', () async {
    final client = _FakeAccountDeletionClient();
    final repository = AccountDeletionRepository(client: client);
    final ownership = repository.ownsTrips();
    client.currentUserId = 'viewer-2';
    final checked = await ownership;
    expect(checked.when(success: (_) => true, failure: (_) => false), isFalse);

    final erasure = repository.eraseAccount();
    client.currentUserId = 'viewer-3';
    final result = await erasure;
    expect(result.when(success: (_) => true, failure: (_) => false), isFalse);
  });

  test(
    'invokes the canonical erase_account operation with no invented fields',
    () async {
      final client = _FakeAccountDeletionClient(
        lifecycleResponse: {'status': 'completed'},
      );
      final repository = AccountDeletionRepository(client: client);

      final result = await repository.eraseAccount();

      expect(client.functionName, 'delete-trip-private');
      expect(client.body, {'action': 'erase_account'});
      expect(
        result.when(success: (value) => value, failure: (_) => null),
        AccountErasureOutcome.completed,
      );
    },
  );

  test('preserves pending rather than presenting it as completed', () async {
    final repository = AccountDeletionRepository(
      client: _FakeAccountDeletionClient(
        lifecycleResponse: {'status': 'pending'},
      ),
    );

    final result = await repository.eraseAccount();

    expect(
      result.when(success: (value) => value, failure: (_) => null),
      AccountErasureOutcome.pending,
    );
  });

  test('checks the authenticated user for owned trips', () async {
    final client = _FakeAccountDeletionClient(ownedTripIds: ['trip-1']);
    final repository = AccountDeletionRepository(client: client);

    final result = await repository.ownsTrips();

    expect(client.ownerSubjectId, 'viewer-1');
    expect(
      result.when(success: (value) => value, failure: (_) => false),
      isTrue,
    );
  });
}

class _FakeAccountDeletionClient implements AccountDeletionClient {
  _FakeAccountDeletionClient({
    this.lifecycleResponse = const {'status': 'completed'},
    this.ownedTripIds = const [],
  });

  final Object? lifecycleResponse;
  final List<String> ownedTripIds;
  String? functionName;
  Map<String, Object?>? body;
  String? ownerSubjectId;

  @override
  String? currentUserId = 'viewer-1';

  @override
  bool get isRecentlyAuthenticated => true;

  @override
  bool get canReauthenticate => false;

  @override
  Future<List<String>> findOwnedTripIds(String subjectId) async {
    ownerSubjectId = subjectId;
    return ownedTripIds;
  }

  @override
  Future<Object?> invokeLifecycle(
    String name,
    Map<String, Object?> requestBody,
  ) async {
    functionName = name;
    body = requestBody;
    return lifecycleResponse;
  }

  @override
  Future<void> reauthenticate() async {}

  @override
  Future<void> unregisterPushToken() async {}

  @override
  Future<void> clearViewerCaches(String userId) async {}

  @override
  Future<void> signOutLocally() async {}
}
