import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/presentation/auth/viewmodels/post_login_registrar.dart';

// Auth Repository Provider
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return sl<AuthRepository>();
});

final postLoginRegistrarProvider = Provider<PostLoginRegistrar>((ref) {
  return sl<PostLoginRegistrar>();
});

// Auth State Stream Provider (로그인 여부 실시간 구독)
final authStateProvider = StreamProvider<AuthState>((ref) {
  final authRepository = ref.watch(authRepositoryProvider);
  return authRepository.authStateChanges;
});

// 현재 로그인 유저 프로필이나 정보 조회용 Simple Provider
final currentUserProvider = Provider<User?>((ref) {
  final authState = ref.watch(authStateProvider);
  final authRepository = ref.watch(authRepositoryProvider);
  return authState.when(
    data: (state) => state.session?.user,
    loading: () => authRepository.currentUser,
    error: (_, _) => null,
  );
});

final workspaceCacheCleanerProvider = Provider<WorkspaceCacheCleaner>(
  (ref) => const LocalWorkspaceCacheCleaner(),
);

/// The active workspace viewer. Its generation changes only when the account
/// identity changes, never when a session token is refreshed for the same user.
class WorkspaceViewerIdentity {
  const WorkspaceViewerIdentity({
    required this.userId,
    required this.generation,
  });

  final String userId;
  final int generation;

  @override
  bool operator ==(Object other) =>
      other is WorkspaceViewerIdentity &&
      other.userId == userId &&
      other.generation == generation;

  @override
  int get hashCode => Object.hash(userId, generation);
}

class WorkspaceViewerIdentityController
    extends Notifier<WorkspaceViewerIdentity?> {
  String? _lastUserId;
  WorkspaceViewerIdentity? _identity;
  late WorkspaceCacheCleaner _cacheCleaner;
  var _generation = 0;

  @override
  WorkspaceViewerIdentity? build() {
    _cacheCleaner = ref.watch(workspaceCacheCleanerProvider);
    final nextUserId = ref.watch(currentUserProvider)?.id;
    if (_lastUserId == nextUserId) {
      return _identity;
    }

    final priorUserId = _lastUserId;
    _lastUserId = nextUserId;
    _generation += 1;
    _identity =
        nextUserId == null
            ? null
            : WorkspaceViewerIdentity(
              userId: nextUserId,
              generation: _generation,
            );

    if (priorUserId != null) {
      unawaited(_removePriorViewerCaches(priorUserId));
    } else if (nextUserId != null) {
      unawaited(_cacheCleaner.clearLegacyCaches());
    }

    return _identity;
  }

  Future<void> _removePriorViewerCaches(String userId) async {
    await Future.wait([
      _cacheCleaner.clearViewerCaches(userId),
      _cacheCleaner.clearLegacyCaches(),
    ]);
  }
}

final workspaceViewerIdentityControllerProvider = NotifierProvider<
  WorkspaceViewerIdentityController,
  WorkspaceViewerIdentity?
>(WorkspaceViewerIdentityController.new);

/// Read this boundary from workspace state. UI callers cannot choose a viewer.
final currentWorkspaceViewerProvider = Provider<WorkspaceViewerIdentity?>(
  (ref) => ref.watch(workspaceViewerIdentityControllerProvider),
);
