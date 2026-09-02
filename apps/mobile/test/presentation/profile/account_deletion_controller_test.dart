import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/account_deletion_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/account_deletion_controller.dart';

void main() {
  test('owned trips block erasure before the lifecycle operation', () async {
    final repository = _FakeAccountDeletionRepository(hasOwnedTrips: true);
    final container = _container(repository);
    final controller = container.read(
      accountDeletionControllerProvider.notifier,
    );

    await controller.requestDeletion();

    expect(
      container.read(accountDeletionControllerProvider).status,
      AccountDeletionStatus.ownerTripBlocked,
    );
    expect(repository.eraseCalls, 0);
  });

  test(
    'supported stale sessions require reauthentication before erasure',
    () async {
      final repository = _FakeAccountDeletionRepository(
        recentlyAuthenticated: false,
        supportsReauthentication: true,
      );
      final container = _container(repository);
      final controller = container.read(
        accountDeletionControllerProvider.notifier,
      );

      await controller.requestDeletion();
      expect(
        container.read(accountDeletionControllerProvider).status,
        AccountDeletionStatus.reauthenticationRequired,
      );

      await controller.reauthenticateAndRetry();

      expect(
        container.read(accountDeletionControllerProvider).status,
        AccountDeletionStatus.completed,
      );
      expect(repository.events, [
        'reauthenticate',
        'erase',
        'push',
        'cache',
        'signOut',
      ]);
    },
  );

  test(
    'unsupported stale sessions require a fresh sign-in without false reauth',
    () async {
      final repository = _FakeAccountDeletionRepository(
        recentlyAuthenticated: false,
      );
      final container = _container(repository);
      final controller = container.read(
        accountDeletionControllerProvider.notifier,
      );

      await controller.requestDeletion();

      final state = container.read(accountDeletionControllerProvider);
      expect(state.status, AccountDeletionStatus.reauthenticationRequired);
      expect(state.canReauthenticate, isFalse);
      expect(state.message, contains('다시 로그인'));
      expect(repository.eraseCalls, 0);
    },
  );

  test(
    'pending lifecycle response stays retryable and never runs cleanup',
    () async {
      final repository = _FakeAccountDeletionRepository(
        outcomes: [AccountErasureOutcome.pending],
      );
      final container = _container(repository);
      final controller = container.read(
        accountDeletionControllerProvider.notifier,
      );

      await controller.requestDeletion();

      expect(
        container.read(accountDeletionControllerProvider).status,
        AccountDeletionStatus.pending,
      );
      expect(
        container.read(accountDeletionControllerProvider).canRetry,
        isTrue,
      );
      expect(repository.events, ['erase']);
    },
  );

  test('failed lifecycle operation can be retried idempotently', () async {
    final repository = _FakeAccountDeletionRepository(
      outcomes: [AccountErasureOutcome.failed, AccountErasureOutcome.completed],
    );
    final container = _container(repository);
    final controller = container.read(
      accountDeletionControllerProvider.notifier,
    );

    await controller.requestDeletion();
    expect(
      container.read(accountDeletionControllerProvider).status,
      AccountDeletionStatus.error,
    );

    await controller.retry();

    expect(
      container.read(accountDeletionControllerProvider).status,
      AccountDeletionStatus.completed,
    );
    expect(repository.eraseCalls, 2);
    expect(repository.events, ['erase', 'erase', 'push', 'cache', 'signOut']);
  });
}

ProviderContainer _container(AccountDeletionRepositoryContract repository) {
  final container = ProviderContainer(
    overrides: [
      accountDeletionRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

class _FakeAccountDeletionRepository
    implements AccountDeletionRepositoryContract {
  _FakeAccountDeletionRepository({
    this.hasOwnedTrips = false,
    this.recentlyAuthenticated = true,
    this.supportsReauthentication = false,
    List<AccountErasureOutcome>? outcomes,
  }) : _outcomes = outcomes ?? [AccountErasureOutcome.completed];

  final bool hasOwnedTrips;
  bool recentlyAuthenticated;
  final bool supportsReauthentication;
  final List<AccountErasureOutcome> _outcomes;
  final List<String> events = [];
  int eraseCalls = 0;

  @override
  String? get currentUserId => 'viewer-1';

  @override
  bool get isRecentlyAuthenticated => recentlyAuthenticated;

  @override
  bool get canReauthenticate => supportsReauthentication;

  @override
  Future<Result<bool, Exception>> ownsTrips() async =>
      Result.success(hasOwnedTrips);

  @override
  Future<Result<void, Exception>> reauthenticate() async {
    events.add('reauthenticate');
    recentlyAuthenticated = true;
    return const Result.success(null);
  }

  @override
  Future<Result<AccountErasureOutcome, Exception>> eraseAccount() async {
    events.add('erase');
    return Result.success(_outcomes[eraseCalls++]);
  }

  @override
  Future<void> unregisterPushToken() async => events.add('push');

  @override
  Future<void> clearViewerCaches(String userId) async => events.add('cache');

  @override
  Future<void> signOutLocally() async => events.add('signOut');
}
