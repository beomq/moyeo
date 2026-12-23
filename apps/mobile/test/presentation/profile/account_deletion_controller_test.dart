import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/account_deletion_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/account_deletion_controller.dart';

void main() {
  test('first retry after disposal retries a late failed cache step', () async {
    final repo = _FakeAccountDeletionRepository(stopAt: 'cache');
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 1),
        ),
        accountDeletionRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    final provider = accountDeletionControllerProvider;
    final subscription = container.listen(provider, (_, _) {});
    final request = container.read(provider.notifier).requestDeletion;
    final run = request();
    await repo.entered.future;
    subscription.close();
    await container.pump();
    expect(container.exists(provider), isFalse);
    repo.release.completeError(StateError('synthetic cache failure'));
    await run;
    await request();
    expect(repo.events, ['erase', 'push', 'cache']);

    final next = container.listen(provider, (_, _) {});
    expect(next.read().canRetry, isTrue);
    await container.read(provider.notifier).retry();
    expect(repo.events, ['erase', 'push', 'cache', 'cache', 'signOut']);
    expect(repo.ownershipCalls, 1);
    expect(next.read().status, AccountDeletionStatus.completed);
    next.close();
  });

  test('remounted cleanup joins the in-flight step', () async {
    final repo = _FakeAccountDeletionRepository(stopAt: 'cache');
    final container = _container(repo);
    final oldRun = container.read(accountDeletionControllerProvider.notifier).requestDeletion();
    await repo.entered.future;
    container.invalidate(accountDeletionControllerProvider);
    final retry = container.read(accountDeletionControllerProvider.notifier).retry();
    repo.release.complete();
    await Future.wait([oldRun, retry]);
    expect(repo.events, ['erase', 'push', 'cache', 'signOut']);
    expect(container.read(accountDeletionControllerProvider).status, AccountDeletionStatus.completed);
  });

  test('a lost reply arriving as failure is not shown to the new viewer', () async {
    final repo = _FakeAccountDeletionRepository(stopAt: 'erase')..lostReply = true;
    var viewer = const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 1);
    final container = _container(repo, viewer: () => viewer);
    final run = container.read(accountDeletionControllerProvider.notifier).requestDeletion();
    await repo.entered.future;
    viewer = const WorkspaceViewerIdentity(userId: 'viewer-2', generation: 2);
    repo.subject = viewer.userId;
    container.invalidate(currentWorkspaceViewerProvider);
    repo.release.complete();
    await run;
    final state = container.read(accountDeletionControllerProvider);
    expect(state.message, isNull);
    expect(state.status, AccountDeletionStatus.idle);
    expect(repo.events, ['erase']);
  });
  test('returning to the profile retries known terminal cleanup only', () async {
    final repo = _FakeAccountDeletionRepository()..failCache = true;
    final container = _container(repo);
    await container.read(accountDeletionControllerProvider.notifier).requestDeletion();
    container.invalidate(accountDeletionControllerProvider);
    expect(container.read(accountDeletionControllerProvider).canRetry, isTrue);
    repo.failCache = false;
    await container.read(accountDeletionControllerProvider.notifier).retry();
    expect(repo.events, ['erase', 'push', 'cache', 'cache', 'signOut']);
  });
  test('equal viewer refresh and duplicate tap share one in-flight operation', () async {
    final repo = _FakeAccountDeletionRepository(stopAt: 'erase');
    final container = _container(repo);
    final controller = container.read(accountDeletionControllerProvider.notifier);
    final operation = controller.requestDeletion();
    await repo.entered.future;
    container.invalidate(currentWorkspaceViewerProvider);
    await controller.requestDeletion();
    repo.release.complete();
    await operation;
    expect(repo.ownershipCalls, 1);
    expect(repo.events, ['erase', 'push', 'cache', 'signOut']);
    expect(container.read(accountDeletionControllerProvider).status, AccountDeletionStatus.completed);
  });

  test('disposed controller drops a late reply and captured callback', () async {
    final repo = _FakeAccountDeletionRepository(stopAt: 'erase');
    final container = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWithValue(
        const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 1),
      ),
      accountDeletionRepositoryProvider.overrideWithValue(repo),
    ]);
    final request = container.read(accountDeletionControllerProvider.notifier).requestDeletion;
    final operation = request();
    await repo.entered.future;
    container.dispose();
    repo.release.complete();
    await operation;
    await request();
    expect(repo.events, ['erase']);
    expect(repo.ownershipCalls, 1);
  });

  test('repository-only switch during cleanup cannot start the next step', () async {
    final repo = _FakeAccountDeletionRepository(stopAt: 'push');
    final container = _container(repo);
    final operation = container.read(accountDeletionControllerProvider.notifier).requestDeletion();
    await repo.entered.future;
    repo.subject = 'viewer-2';
    repo.release.complete();
    await operation;
    expect(repo.events, ['erase', 'push']);
  });
  for (final boundary in ['ownership', 'reauthenticate', 'erase', 'push', 'cache', 'signOut']) {
    test('completion at $boundary cannot outlive the viewer generation', () async {
      final repo = _FakeAccountDeletionRepository(
        stopAt: boundary,
        recentlyAuthenticated: boundary != 'reauthenticate',
        supportsReauthentication: true,
      );
      var viewer = const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 1);
      final container = _container(repo, viewer: () => viewer);
      final controller = container.read(accountDeletionControllerProvider.notifier);
      if (boundary == 'reauthenticate') await controller.requestDeletion();
      final run = boundary == 'reauthenticate'
          ? controller.reauthenticateAndRetry()
          : controller.requestDeletion();
      await repo.entered.future;
      final prior = [...repo.events];
      for (final next in [
        const WorkspaceViewerIdentity(userId: 'viewer-2', generation: 2),
        const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 3),
      ]) {
        viewer = next;
        container.invalidate(currentWorkspaceViewerProvider);
        container.read(currentWorkspaceViewerProvider);
      }
      repo.release.complete();
      await run;
      expect(repo.events, prior);
      expect(container.read(accountDeletionControllerProvider).status, AccountDeletionStatus.idle);
    });
  }

  test('repository mismatch does not start work or publish an error', () async {
    final repo = _FakeAccountDeletionRepository()..subject = 'viewer-2';
    final container = _container(repo);
    await container.read(accountDeletionControllerProvider.notifier).requestDeletion();
    expect(repo.ownershipCalls, 0);
    expect(container.read(accountDeletionControllerProvider).status, AccountDeletionStatus.idle);
  });

  test('a pending retry belongs to its original viewer', () async {
    final repo = _FakeAccountDeletionRepository(outcomes: [AccountErasureOutcome.pending, AccountErasureOutcome.completed]);
    var viewer = const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 1);
    final container = _container(repo, viewer: () => viewer);
    final controller = container.read(accountDeletionControllerProvider.notifier);
    await controller.requestDeletion();
    final retry = controller.retry;
    viewer = const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 3);
    container.invalidate(currentWorkspaceViewerProvider);
    await retry();
    expect(repo.events, ['erase']);
    expect(container.read(accountDeletionControllerProvider).status, AccountDeletionStatus.idle);
  });

  test('terminal cache failure retries cleanup before sign-out, not erasure', () async {
    final repo = _FakeAccountDeletionRepository()..failCache = true;
    final container = _container(repo);
    final controller = container.read(accountDeletionControllerProvider.notifier);
    await controller.requestDeletion();
    expect(repo.events, ['erase', 'push', 'cache']);
    expect(container.read(accountDeletionControllerProvider).status, AccountDeletionStatus.error);
    repo.failCache = false;
    await controller.retry();
    expect(repo.events, ['erase', 'push', 'cache', 'cache', 'signOut']);
    expect(container.read(accountDeletionControllerProvider).status, AccountDeletionStatus.completed);
  });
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

ProviderContainer _container(AccountDeletionRepositoryContract repository, {
  WorkspaceViewerIdentity Function()? viewer,
}) {
  final container = ProviderContainer(
    overrides: [
      currentWorkspaceViewerProvider.overrideWith((_) => viewer?.call() ??
          const WorkspaceViewerIdentity(userId: 'viewer-1', generation: 1)),
      accountDeletionRepositoryProvider.overrideWithValue(repository),
    ],
  );
  addTearDown(container.dispose);
  container.listen(accountDeletionControllerProvider, (_, _) {});
  return container;
}

class _FakeAccountDeletionRepository
    implements AccountDeletionRepositoryContract {
  _FakeAccountDeletionRepository({
    this.stopAt,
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
  int ownershipCalls = 0;
  String subject = 'viewer-1';
  bool failCache = false;
  bool lostReply = false;
  final String? stopAt;
  final entered = Completer<void>();
  final release = Completer<void>();
  Future<void> pause(String step) async {
    if (step == stopAt && !entered.isCompleted) {
      entered.complete();
      await release.future;
    }
  }

  @override
  String? get currentUserId => subject;

  @override
  bool get isRecentlyAuthenticated => recentlyAuthenticated;

  @override
  bool get canReauthenticate => supportsReauthentication;

  @override
  Future<Result<bool, Exception>> ownsTrips() async {
    ownershipCalls++;
    await pause('ownership');
    return Result.success(hasOwnedTrips);
  }

  @override
  Future<Result<void, Exception>> reauthenticate() async {
    events.add('reauthenticate');
    await pause('reauthenticate');
    recentlyAuthenticated = true;
    return const Result.success(null);
  }

  @override
  Future<Result<AccountErasureOutcome, Exception>> eraseAccount() async {
    events.add('erase');
    await pause('erase');
    if (lostReply) return Result.failure(Exception('synthetic lost reply'));
    return Result.success(_outcomes[eraseCalls++]);
  }

  @override
  Future<void> unregisterPushToken() async {
    events.add('push');
    await pause('push');
  }

  @override
  Future<void> clearViewerCaches(String userId) async {
    events.add('cache');
    await pause('cache');
    if (failCache) throw StateError('synthetic');
  }

  @override
  Future<void> signOutLocally() async {
    events.add('signOut');
    await pause('signOut');
  }
}
