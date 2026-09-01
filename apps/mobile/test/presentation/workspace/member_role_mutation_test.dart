import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/member_management_viewmodel.dart';

/// Fake repository that returns pre-configured CAS and read results.
class _FakeTripRepository implements TripRepository {
  MemberRoleCasResult casResult = const MemberRoleCasResult.applied();
  MemberRoleReadResult readResult = const MemberRoleReadResult.found('editor');

  @override
  Future<MemberRoleCasResult> compareAndSetMemberRole({
    required String tripId,
    required String userId,
    required String role,
  }) async => casResult;

  @override
  Future<MemberRoleReadResult> readMemberRole({
    required String tripId,
    required String userId,
  }) async => readResult;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Repository whose CAS call never completes (for timeout testing).
class _HangingTripRepository implements TripRepository {
  @override
  Future<MemberRoleCasResult> compareAndSetMemberRole({
    required String tripId,
    required String userId,
    required String role,
  }) => Future.delayed(
    const Duration(hours: 1),
    () => const MemberRoleCasResult.applied(),
  );

  @override
  Future<MemberRoleReadResult> readMemberRole({
    required String tripId,
    required String userId,
  }) async => const MemberRoleReadResult.found('editor');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeTripRepository repository;
  late ProviderContainer container;

  MemberMutationState currentState() =>
      container.read(memberManagementViewModelProvider);

  setUp(() {
    repository = _FakeTripRepository();
    container = ProviderContainer();
    container
        .read(memberManagementViewModelProvider.notifier)
        .configure(repository: repository, tripId: 'trip-1');
  });

  tearDown(() => container.dispose());

  group('CAS applied', () {
    test('returns memberSuccess when update returns matching row', () async {
      repository.casResult = const MemberRoleCasResult.applied();

      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.memberSuccess);
      expect(currentState().targetUserId, 'user-2');
      expect(currentState().requestedRole, 'editor');
    });
  });

  group('CAS needsRecheck', () {
    test('recheck finds requested role → memberSuccess', () async {
      repository.casResult = const MemberRoleCasResult.needsRecheck();
      repository.readResult = const MemberRoleReadResult.found('editor');

      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.memberSuccess);
    });

    test('recheck finds different role → memberConflict', () async {
      repository.casResult = const MemberRoleCasResult.needsRecheck();
      repository.readResult = const MemberRoleReadResult.found('viewer');

      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.memberConflict);
    });

    test('recheck finds missing → memberMissing', () async {
      repository.casResult = const MemberRoleCasResult.needsRecheck();
      repository.readResult = const MemberRoleReadResult.missing();

      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.memberMissing);
    });

    test('recheck terminal → memberTerminal', () async {
      repository.casResult = const MemberRoleCasResult.needsRecheck();
      repository.readResult = MemberRoleReadResult.terminal(
        Exception('network error'),
      );

      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.memberTerminal);
    });
  });

  group('CAS terminal', () {
    test('returns memberTerminal with error message', () async {
      repository.casResult = MemberRoleCasResult.terminal(
        Exception('RLS denied'),
      );

      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.memberTerminal);
      expect(currentState().errorMessage, 'RLS denied');
    });
  });

  group('terminal rejection', () {
    test('rejects self-target', () async {
      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'owner-1',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.idle);
    });

    test('rejects owner target', () async {
      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: true,
          );

      expect(currentState().status, MemberMutationStatus.idle);
    });

    test('rejects invalid role', () async {
      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'owner',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );

      expect(currentState().status, MemberMutationStatus.idle);
    });
  });

  group('timeout', () {
    test('mutation timeout at 15s → memberTimeout', () {
      fakeAsync((async) {
        final hangingRepo = _HangingTripRepository();
        container
            .read(memberManagementViewModelProvider.notifier)
            .configure(repository: hangingRepo, tripId: 'trip-1');

        container
            .read(memberManagementViewModelProvider.notifier)
            .requestRoleChange(
              userId: 'user-2',
              role: 'editor',
              currentViewerId: 'owner-1',
              isTargetOwner: false,
            );

        expect(currentState().status, MemberMutationStatus.mutating);

        async.elapse(const Duration(seconds: 15));

        expect(currentState().status, MemberMutationStatus.memberTimeout);
      });
    });
  });

  group('explicit recheck', () {
    test('recheckState finds requested role → memberSuccess', () async {
      repository.readResult = const MemberRoleReadResult.found('editor');

      await container
          .read(memberManagementViewModelProvider.notifier)
          .recheckState(userId: 'user-2', requestedRole: 'editor');

      expect(currentState().status, MemberMutationStatus.memberSuccess);
    });

    test('recheckState finds other role → memberConflict', () async {
      repository.readResult = const MemberRoleReadResult.found('viewer');

      await container
          .read(memberManagementViewModelProvider.notifier)
          .recheckState(userId: 'user-2', requestedRole: 'editor');

      expect(currentState().status, MemberMutationStatus.memberConflict);
    });

    test('recheckState missing → memberMissing', () async {
      repository.readResult = const MemberRoleReadResult.missing();

      await container
          .read(memberManagementViewModelProvider.notifier)
          .recheckState(userId: 'user-2', requestedRole: 'editor');

      expect(currentState().status, MemberMutationStatus.memberMissing);
    });
  });

  group('reset', () {
    test('resets to idle', () async {
      repository.casResult = const MemberRoleCasResult.applied();
      await container
          .read(memberManagementViewModelProvider.notifier)
          .requestRoleChange(
            userId: 'user-2',
            role: 'editor',
            currentViewerId: 'owner-1',
            isTargetOwner: false,
          );
      expect(currentState().status, MemberMutationStatus.memberSuccess);

      container.read(memberManagementViewModelProvider.notifier).reset();
      expect(currentState().status, MemberMutationStatus.idle);
      expect(currentState().targetUserId, isNull);
    });
  });
}
