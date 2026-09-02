import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

class AccountDeletionController
    extends AutoDisposeNotifier<AccountDeletionState> {
  AccountDeletionController({AccountDeletionRepositoryContract? repository})
    : _injectedRepository = repository;

  final AccountDeletionRepositoryContract? _injectedRepository;
  late AccountDeletionRepositoryContract _repository;
  bool _terminalLifecycleCompleted = false;

  @override
  AccountDeletionState build() {
    _repository =
        _injectedRepository ?? ref.watch(accountDeletionRepositoryProvider);
    return const AccountDeletionState();
  }

  Future<void> requestDeletion() async {
    if (state.isBusy) return;
    if (_terminalLifecycleCompleted) {
      await _completeLocalCleanup();
      return;
    }

    state = const AccountDeletionState(
      status: AccountDeletionStatus.checkingOwnerTrips,
    );
    final ownership = await _repository.ownsTrips();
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

    await _invokeErasure();
  }

  Future<void> reauthenticateAndRetry() async {
    if (state.status != AccountDeletionStatus.reauthenticationRequired ||
        !state.canReauthenticate) {
      return;
    }
    state = const AccountDeletionState(
      status: AccountDeletionStatus.reauthenticating,
    );
    final result = await _repository.reauthenticate();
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
      await requestDeletion();
    }
  }

  Future<void> retry() => requestDeletion();

  Future<void> _invokeErasure() async {
    state = const AccountDeletionState(
      status: AccountDeletionStatus.submitting,
    );
    final result = await _repository.eraseAccount();
    await result.when(
      success: (outcome) async {
        switch (outcome) {
          case AccountErasureOutcome.completed:
            _terminalLifecycleCompleted = true;
            await _completeLocalCleanup();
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

  Future<void> _completeLocalCleanup() async {
    final userId = _repository.currentUserId;
    if (userId == null) {
      state = const AccountDeletionState(
        status: AccountDeletionStatus.completed,
      );
      return;
    }

    Object? cleanupError;
    try {
      await _repository.unregisterPushToken();
    } catch (error) {
      cleanupError = error;
    }
    try {
      await _repository.clearViewerCaches(userId);
    } catch (error) {
      cleanupError ??= error;
    }
    try {
      await _repository.signOutLocally();
    } catch (error) {
      cleanupError ??= error;
    }

    state =
        cleanupError == null
            ? const AccountDeletionState(
              status: AccountDeletionStatus.completed,
            )
            : const AccountDeletionState(
              status: AccountDeletionStatus.error,
              message: '계정은 삭제되었지만 기기 정리를 완료하지 못했습니다. 다시 시도해 주세요.',
            );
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
