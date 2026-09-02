import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/repositories/account_deletion_repository.dart';

void main() {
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
  String? get currentUserId => 'viewer-1';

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
