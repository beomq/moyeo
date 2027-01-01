import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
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

class MemberManagementViewModel extends FamilyNotifier<MemberMutationState, String> {
  int _flightGeneration = 0;

  @override
  MemberMutationState build(String tripId) {
    ref.watch(currentWorkspaceViewerProvider);
    ref.onDispose(() => _flightGeneration++);
    return const MemberMutationState();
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
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer?.userId != currentViewerId) return;
    if (userId == currentViewerId) return;
    if (isTargetOwner) return;
    if (role != 'editor' && role != 'viewer') return;

    final generation = ++_flightGeneration;

    state = MemberMutationState(
      targetUserId: userId,
      requestedRole: role,
      status: MemberMutationStatus.mutating,
    );

    final MemberRoleCasResult casResult;
    try {
      casResult = await ref.read(tripRepositoryProvider).compareAndSetMemberRole(
        tripId: arg,
        userId: userId,
        role: role,
      ).timeout(memberMutationTimeout);
    } on TimeoutException {
      if (_flightGeneration == generation) {
        state = state.copyWith(status: MemberMutationStatus.memberTimeout);
      }
      return;
    }
    if (_flightGeneration != generation ||
        ref.read(currentWorkspaceViewerProvider) != viewer) {
      return;
    }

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
    await _recheckTarget(generation, userId, requestedRole);
  }

  Future<void> _recheckTarget(
    int generation,
    String userId,
    String requestedRole,
  ) async {
    state = MemberMutationState(
      targetUserId: userId,
      requestedRole: requestedRole,
      status: MemberMutationStatus.rechecking,
    );
    final MemberRoleReadResult resolved;
    try {
      resolved = await ref.read(tripRepositoryProvider).readMemberRole(
        tripId: arg,
        userId: userId,
      ).timeout(memberReconciliationTimeout);
    } on TimeoutException {
      if (_flightGeneration == generation) {
        state = state.copyWith(status: MemberMutationStatus.memberUncertain);
      }
      return;
    }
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
        state = state.copyWith(
          status: MemberMutationStatus.memberTerminal,
          errorMessage: error.toString().replaceAll('Exception: ', ''),
        );
    }
  }

  /// Resets to idle for a new mutation cycle.
  void reset() {
    _flightGeneration++;
    state = const MemberMutationState();
  }
}

final memberManagementViewModelProvider =
    NotifierProvider.family<MemberManagementViewModel, MemberMutationState, String>(
      MemberManagementViewModel.new,
    );
