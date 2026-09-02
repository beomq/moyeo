import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/data/repositories/trip_repository.dart';

/// Stable mutation status for a single member-role change.
enum MemberMutationStatus {
  idle,
  mutating,
  memberTimeout,
  rechecking,
  memberUncertain,
  memberSuccess,
  memberConflict,
  memberMissing,
  memberTerminal;

  bool get isTerminal => this == memberMissing || this == memberTerminal;

  bool get canRetry => this == memberTimeout || this == memberUncertain;

  bool get isBusy => this == mutating || this == rechecking;
}

@immutable
class MemberMutationState {
  const MemberMutationState({
    this.targetUserId,
    this.requestedRole,
    this.status = MemberMutationStatus.idle,
    this.errorMessage,
  });

  final String? targetUserId;
  final String? requestedRole;
  final MemberMutationStatus status;
  final String? errorMessage;

  MemberMutationState copyWith({
    String? targetUserId,
    String? requestedRole,
    MemberMutationStatus? status,
    String? errorMessage,
  }) {
    return MemberMutationState(
      targetUserId: targetUserId ?? this.targetUserId,
      requestedRole: requestedRole ?? this.requestedRole,
      status: status ?? this.status,
      errorMessage: errorMessage,
    );
  }
}

/// Duration after which a CAS mutation is considered timed out.
const memberMutationTimeout = Duration(seconds: 15);

/// Duration for the explicit reconciliation read after timeout.
const memberReconciliationTimeout = Duration(seconds: 10);

class MemberManagementViewModel extends Notifier<MemberMutationState> {
  late TripRepository _repository;
  late String _tripId;
  Timer? _mutationTimer;
  Timer? _reconciliationTimer;
  int _flightGeneration = 0;

  @override
  MemberMutationState build() {
    ref.onDispose(_cancelTimers);
    return const MemberMutationState();
  }

  void configure({required TripRepository repository, required String tripId}) {
    _repository = repository;
    _tripId = tripId;
  }

  /// Initiates a single-flight CAS role mutation.
  /// Rejects if already busy or if the target is self/owner/stale.
  Future<void> requestRoleChange({
    required String userId,
    required String role,
    required String currentViewerId,
    required bool isTargetOwner,
  }) async {
    // Terminal rejection: self, owner target, or already in-flight.
    if (state.status.isBusy) return;
    if (userId == currentViewerId) return;
    if (isTargetOwner) return;
    if (role != 'editor' && role != 'viewer') return;

    final generation = ++_flightGeneration;
    _cancelTimers();

    state = MemberMutationState(
      targetUserId: userId,
      requestedRole: role,
      status: MemberMutationStatus.mutating,
    );

    // Start 15-second timeout.
    _mutationTimer = Timer(memberMutationTimeout, () {
      if (_flightGeneration != generation) return;
      if (state.status != MemberMutationStatus.mutating) return;
      state = state.copyWith(status: MemberMutationStatus.memberTimeout);
    });

    final casResult = await _repository.compareAndSetMemberRole(
      tripId: _tripId,
      userId: userId,
      role: role,
    );

    // Late completion guard.
    if (_flightGeneration != generation) return;
    _mutationTimer?.cancel();
    _mutationTimer = null;

    switch (casResult) {
      case MemberRoleCasApplied():
        state = state.copyWith(status: MemberMutationStatus.memberSuccess);
      case MemberRoleCasNeedsRecheck():
        await _recheckTarget(generation, userId, role);
      case MemberRoleCasTerminal(:final error):
        state = state.copyWith(
          status: MemberMutationStatus.memberTerminal,
          errorMessage: error.toString().replaceAll('Exception: ', ''),
        );
    }
  }

  /// Explicit reconciliation after timeout or uncertain state.
  Future<void> recheckState({
    required String userId,
    required String requestedRole,
  }) async {
    if (state.status.isBusy) return;
    final generation = ++_flightGeneration;
    _cancelTimers();

    state = MemberMutationState(
      targetUserId: userId,
      requestedRole: requestedRole,
      status: MemberMutationStatus.rechecking,
    );

    await _recheckTarget(generation, userId, requestedRole);
  }

  Future<void> _recheckTarget(
    int generation,
    String userId,
    String requestedRole,
  ) async {
    // 10-second reconciliation timeout.
    final completer = Completer<MemberRoleReadResult>();
    _reconciliationTimer = Timer(memberReconciliationTimeout, () {
      if (!completer.isCompleted) {
        completer.complete(
          MemberRoleReadResult.terminal(Exception('권한 확인 시간이 초과되었습니다.')),
        );
      }
    });

    final readResult = await _repository.readMemberRole(
      tripId: _tripId,
      userId: userId,
    );

    if (_flightGeneration != generation) return;
    _reconciliationTimer?.cancel();
    _reconciliationTimer = null;

    if (!completer.isCompleted) {
      completer.complete(readResult);
    }
    final resolved = await completer.future;
    if (_flightGeneration != generation) return;

    switch (resolved) {
      case MemberRoleReadFound(:final role):
        if (role == requestedRole) {
          state = state.copyWith(status: MemberMutationStatus.memberSuccess);
        } else {
          state = state.copyWith(status: MemberMutationStatus.memberConflict);
        }
      case MemberRoleReadMissing():
        state = state.copyWith(status: MemberMutationStatus.memberMissing);
      case MemberRoleReadTerminal(:final error):
        // Distinguish timeout from other failures.
        final isTimeout = error.toString().contains('시간이 초과되었습니다');
        state = state.copyWith(
          status:
              isTimeout
                  ? MemberMutationStatus.memberUncertain
                  : MemberMutationStatus.memberTerminal,
          errorMessage: error.toString().replaceAll('Exception: ', ''),
        );
    }
  }

  /// Resets to idle for a new mutation cycle.
  void reset() {
    _cancelTimers();
    _flightGeneration++;
    state = const MemberMutationState();
  }

  void _cancelTimers() {
    _mutationTimer?.cancel();
    _mutationTimer = null;
    _reconciliationTimer?.cancel();
    _reconciliationTimer = null;
  }
}

final memberManagementViewModelProvider =
    NotifierProvider<MemberManagementViewModel, MemberMutationState>(
      MemberManagementViewModel.new,
    );
