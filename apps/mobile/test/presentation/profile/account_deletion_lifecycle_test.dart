import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/account_deletion_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/account_deletion_controller.dart';

void main() {
  test('deletion status does not leak into the next account session', () async {
    // Given a completed deletion for the previous account
    final repository = _FakeAccountDeletionRepository();
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
        ),
        accountDeletionRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);

    final subscription = container.listen(
      accountDeletionControllerProvider,
      (_, _) {},
    );
    await container
        .read(accountDeletionControllerProvider.notifier)
        .requestDeletion();
    expect(
      container.read(accountDeletionControllerProvider).status,
      AccountDeletionStatus.completed,
    );

    // When the profile screen is torn down on sign-out and a new account opens it
    subscription.close();
    await Future<void>.delayed(Duration.zero);

    // Then the next reader must start from a clean state
    expect(
      container.read(accountDeletionControllerProvider).status,
      AccountDeletionStatus.idle,
    );
  });
}

class _FakeAccountDeletionRepository
    implements AccountDeletionRepositoryContract {
  @override
  bool get canReauthenticate => false;

  @override
  String? get currentUserId => 'user-1';

  @override
  bool get isRecentlyAuthenticated => true;

  @override
  Future<Result<bool, Exception>> ownsTrips() async =>
      const Result.success(false);

  @override
  Future<Result<AccountErasureOutcome, Exception>> eraseAccount() async =>
      const Result.success(AccountErasureOutcome.completed);

  @override
  Future<Result<void, Exception>> reauthenticate() async =>
      const Result.success(null);

  @override
  Future<void> unregisterPushToken() async {}

  @override
  Future<void> clearViewerCaches(String userId) async {}

  @override
  Future<void> signOutLocally() async {}
}
