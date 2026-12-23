import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/account_deletion_repository.dart';

enum AccountDeletionStatus {
  idle,
  checkingOwnerTrips,
  ownerTripBlocked,
  reauthenticationRequired,
  reauthenticating,
  submitting,
  pending,
  completed,
  error,
}

@immutable
class AccountDeletionState {
  const AccountDeletionState({
    this.status = AccountDeletionStatus.idle,
    this.message,
    this.canReauthenticate = false,
  });

  final AccountDeletionStatus status;
  final String? message;
  final bool canReauthenticate;

  bool get isBusy =>
      status == AccountDeletionStatus.checkingOwnerTrips ||
      status == AccountDeletionStatus.reauthenticating ||
      status == AccountDeletionStatus.submitting;

  bool get canRetry =>
      status == AccountDeletionStatus.pending ||
      status == AccountDeletionStatus.error;
}

final accountDeletionRepositoryProvider =
    Provider<AccountDeletionRepositoryContract>(
      (ref) => AccountDeletionRepository(),
    );

enum _CleanupStep { push, caches, signOut, done }

class _CleanupCheckpoint {
  _CleanupCheckpoint(this.viewer);
  final WorkspaceViewerIdentity viewer;
  _CleanupStep? step;
  Future<void>? inFlight;

  // Settle the shared receipt once, even if every waiting view has gone away.
  Future<void> runStep(AccountDeletionRepositoryContract repository) {
    final current = step!;
    final operation = switch (current) {
      _CleanupStep.push => repository.unregisterPushToken(),
      _CleanupStep.caches => repository.clearViewerCaches(viewer.userId),
      _CleanupStep.signOut => repository.signOutLocally(),
      _CleanupStep.done => throw StateError('Cleanup already complete'),
    };
    return operation.then((_) {
      step = _CleanupStep.values[current.index + 1];
    }).whenComplete(() {
      inFlight = null;
    });
  }
}

// A profile can unmount while a device operation is in flight. Retain its
// receipt for this login, not its controller, UI state or callbacks.
final _checkpointProvider = Provider<_CleanupCheckpoint?>((ref) {
  final viewer = ref.watch(currentWorkspaceViewerProvider);
  return viewer == null ? null : _CleanupCheckpoint(viewer);
});

class _DeletionSession {
  _DeletionSession(this.checkpoint);
  final _CleanupCheckpoint checkpoint;
  WorkspaceViewerIdentity get viewer => checkpoint.viewer;
}

const _cleanupRetry = AccountDeletionState(
  status: AccountDeletionStatus.error,
  message: '계정은 삭제되었지만 기기 정리를 완료하지 못했습니다. 다시 시도해 주세요.',
);

class AccountDeletionController
    extends AutoDisposeNotifier<AccountDeletionState> {
  AccountDeletionController({AccountDeletionRepositoryContract? repository})
    : _injectedRepository = repository;

  final AccountDeletionRepositoryContract? _injectedRepository;
  late AccountDeletionRepositoryContract _repository;
  _DeletionSession? _session;

  @override
  AccountDeletionState build() {
    _repository =
        _injectedRepository ?? ref.watch(accountDeletionRepositoryProvider);
    final checkpoint = ref.watch(_checkpointProvider);
    _session = checkpoint == null ? null : _DeletionSession(checkpoint);
    ref.onDispose(() => _session = null);
    if (checkpoint?.step != null && checkpoint?.step != _CleanupStep.done) {
      return _cleanupRetry;
    }
    return const AccountDeletionState();
  }

  bool _current(_DeletionSession session) =>
      identical(_session, session) &&
      ref.read(currentWorkspaceViewerProvider) == session.viewer &&
      identical(_session, session) &&
      _repository.currentUserId == session.viewer.userId;

  // Capture at render time, not when a dialog or a pending button resolves.
  Future<void> Function() _bind(Future<void> Function(_DeletionSession) action) {
    final session = _session;
    return () async {
      if (session != null && _current(session)) await action(session);
    };
  }

  Future<void> Function() get requestDeletion => _bind(_requestDeletion);
  Future<void> Function() get retry => _bind((session) async {
    if (state.canRetry) await _requestDeletion(session);
  });
  Future<void> Function() get reauthenticateAndRetry => _bind(_reauthenticate);

  Future<void> _requestDeletion(_DeletionSession session) async {
    if (state.isBusy || state.status == AccountDeletionStatus.completed) return;
    if (session.checkpoint.step != null) {
      await _completeLocalCleanup(session);
      return;
    }

    state = const AccountDeletionState(
      status: AccountDeletionStatus.checkingOwnerTrips,
    );
    if (!_current(session)) return;
    final ownership = await _repository.ownsTrips();
    if (!_current(session)) return;
    final ownsTrips = ownership.when<bool?>(
      success: (value) => value,
      failure: (error) {
        state = AccountDeletionState(
          status: AccountDeletionStatus.error,
          message: _message(error),
        );
        return null;
      },
    );
    if (ownsTrips == null) return;
    if (ownsTrips) {
      state = const AccountDeletionState(
        status: AccountDeletionStatus.ownerTripBlocked,
      );
      return;
    }

    if (!_repository.isRecentlyAuthenticated) {
      state = AccountDeletionState(
        status: AccountDeletionStatus.reauthenticationRequired,
        canReauthenticate: _repository.canReauthenticate,
        message:
            _repository.canReauthenticate
                ? '계정 보호를 위해 본인 확인이 필요합니다.'
                : '계정 보호를 위해 다시 로그인한 뒤 탈퇴를 진행해 주세요.',
      );
      return;
    }

    await _invokeErasure(session);
  }

  Future<void> _reauthenticate(_DeletionSession session) async {
    if (state.status != AccountDeletionStatus.reauthenticationRequired ||
        !state.canReauthenticate) {
      return;
    }
    state = const AccountDeletionState(
      status: AccountDeletionStatus.reauthenticating,
    );
    if (!_current(session)) return;
    final result = await _repository.reauthenticate();
    if (!_current(session)) return;
    final succeeded = result.when(
      success: (_) => true,
      failure: (error) {
        state = AccountDeletionState(
          status: AccountDeletionStatus.error,
          message: _message(error),
        );
        return false;
      },
    );
    if (succeeded) {
      state = const AccountDeletionState();
      if (_current(session)) await _requestDeletion(session);
    }
  }

  Future<void> _invokeErasure(_DeletionSession session) async {
    state = const AccountDeletionState(
      status: AccountDeletionStatus.submitting,
    );
    if (!_current(session)) return;
    final result = await _repository.eraseAccount();
    if (!_current(session)) return;
    await result.when(
      success: (outcome) async {
        switch (outcome) {
          case AccountErasureOutcome.completed:
            session.checkpoint.step = _CleanupStep.push;
            await _completeLocalCleanup(session);
          case AccountErasureOutcome.pending:
            state = const AccountDeletionState(
              status: AccountDeletionStatus.pending,
            );
          case AccountErasureOutcome.failed:
            state = const AccountDeletionState(
              status: AccountDeletionStatus.error,
              message: '계정 삭제를 완료하지 못했습니다.',
            );
        }
      },
      failure: (error) async {
        state = AccountDeletionState(
          status: AccountDeletionStatus.error,
          message: _message(error),
        );
      },
    );
  }

  Future<void> _completeLocalCleanup(_DeletionSession session) async {
    state = const AccountDeletionState(status: AccountDeletionStatus.submitting);
    final checkpoint = session.checkpoint;
    try {
      while (_current(session)) {
        final step = checkpoint.step!;
        if (step == _CleanupStep.done) {
          state = const AccountDeletionState(status: AccountDeletionStatus.completed);
          return;
        }
        final operation = checkpoint.inFlight ??= checkpoint.runStep(_repository);
        await operation;
      }
    } catch (_) {
      if (!_current(session)) return;
      state = _cleanupRetry;
    }
  }

  String _message(Object error) =>
      error.toString().replaceAll('Exception: ', '');
}

/// Auto-disposed so a finished deletion never greets the next account with a
/// stale "deletion completed" panel.
final accountDeletionControllerProvider = NotifierProvider.autoDispose<
  AccountDeletionController,
  AccountDeletionState
>(AccountDeletionController.new);
