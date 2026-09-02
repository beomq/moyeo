import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/mappers/expense_mapper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

final workspaceCacheStoreProvider = Provider<WorkspaceCacheStore>(
  (ref) => const LocalWorkspaceCacheStore(),
);

class _ViewerTripWorkspaceViewModel
    extends FamilyNotifier<TripWorkspaceState, ViewerWorkspaceKey> {
  late TripRepository _tripRepository;
  late WorkspaceCacheStore _cacheStore;

  @override
  TripWorkspaceState build(ViewerWorkspaceKey key) {
    _tripRepository = ref.watch(tripRepositoryProvider);
    _cacheStore = ref.watch(workspaceCacheStoreProvider);
    final identity = ref.watch(currentWorkspaceViewerProvider);
    if (!_matchesKey(identity)) {
      return const TripWorkspaceState.loading();
    }

    final generation = identity!.generation;
    Future.microtask(() {
      if (_isCurrentGeneration(generation)) {
        unawaited(loadWorkspace(key.tripId));
      }
    });
    return const TripWorkspaceState.loading();
  }

  ViewerWorkspaceKey get _key => arg;

  bool _matchesKey(WorkspaceViewerIdentity? identity) =>
      identity != null && identity.userId == _key.userId;

  int? _currentGeneration() {
    final identity = ref.read(currentWorkspaceViewerProvider);
    return _matchesKey(identity) ? identity!.generation : null;
  }

  bool _isCurrentGeneration(int generation) {
    final identity = ref.read(currentWorkspaceViewerProvider);
    return _matchesKey(identity) && identity!.generation == generation;
  }

  Result<T, Exception> _identityChanged<T>() =>
      Result.failure(Exception('로그인 사용자가 변경되었습니다.'));

  /// Stale-while-revalidate loading scoped to one immutable viewer/trip key.
  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) async {
    if (targetTripId != _key.tripId) {
      return Result.failure(Exception('여행 정보 요청이 올바르지 않습니다.'));
    }
    final generation = _currentGeneration();
    if (generation == null) {
      return _identityChanged();
    }

    final hasCurrentSuccess = state.maybeWhen(
      success: (_) => true,
      orElse: () => false,
    );

    final cachedRaw = await _cacheStore.readWorkspaceCache(_key);
    if (!_isCurrentGeneration(generation)) {
      return _identityChanged();
    }
    final cachedWorkspace =
        cachedRaw == null
            ? null
            : sanitizeTripWorkspaceForViewer(
              workspace: cachedRaw,
              viewerId: _key.userId,
            );

    if (!hasCurrentSuccess) {
      state =
          cachedWorkspace == null
              ? const TripWorkspaceState.loading()
              : TripWorkspaceState.success(cachedWorkspace);
    }

    final result = await _tripRepository.getTripWorkspace(
      targetTripId,
      includePhotos: includePhotos,
    );
    if (!_isCurrentGeneration(generation)) {
      return _identityChanged();
    }

    return result.when(
      success: (workspace) async {
        final sanitizedWorkspace = sanitizeTripWorkspaceForViewer(
          workspace: workspace,
          viewerId: _key.userId,
        );
        final hydratedWorkspace = _preservePhotosForPartialLoad(
          workspace: sanitizedWorkspace,
          cachedWorkspace: cachedWorkspace,
          includePhotos: includePhotos,
        );
        if (!_isCurrentGeneration(generation)) {
          return _identityChanged();
        }

        state = TripWorkspaceState.success(hydratedWorkspace);
        if (includePhotos) {
          await _saveWorkspaceIfCurrent(hydratedWorkspace, generation);
          if (!_isCurrentGeneration(generation)) {
            return _identityChanged();
          }
        }
        return Result.success(hydratedWorkspace);
      },
      failure: (error) {
        if (cachedWorkspace == null && _isCurrentGeneration(generation)) {
          state = TripWorkspaceState.error(
            error.toString().replaceAll('Exception: ', ''),
          );
        }
        return Result.failure(error);
      },
    );
  }

  Future<void> _saveWorkspaceIfCurrent(
    TripWorkspace workspace,
    int generation,
  ) async {
    if (!_isCurrentGeneration(generation)) {
      return;
    }
    await _cacheStore.saveWorkspaceCache(
      _key,
      sanitizeTripWorkspaceForViewer(
        workspace: workspace,
        viewerId: _key.userId,
      ),
      isCurrent: () => _isCurrentGeneration(generation),
    );
    if (!_isCurrentGeneration(generation)) {
      await _cacheStore.deleteWorkspaceCache(_key);
    }
  }

  TripWorkspace _preservePhotosForPartialLoad({
    required TripWorkspace workspace,
    required TripWorkspace? cachedWorkspace,
    required bool includePhotos,
  }) {
    if (includePhotos || workspace.photos.isNotEmpty) {
      return workspace;
    }

    final currentPhotos = state.whenOrNull(
      success: (currentWorkspace) => currentWorkspace.photos,
    );
    final preservedPhotos =
        currentPhotos?.isNotEmpty == true
            ? currentPhotos!
            : cachedWorkspace?.photos ?? const <Photo>[];

    return preservedPhotos.isEmpty
        ? workspace
        : workspace.copyWith(photos: preservedPhotos);
  }

  void replaceWorkspace(TripWorkspace workspace) {
    final generation = _currentGeneration();
    if (generation == null || workspace.trip.id != _key.tripId) {
      return;
    }
    final sanitized = sanitizeTripWorkspaceForViewer(
      workspace: workspace,
      viewerId: _key.userId,
    );
    state = TripWorkspaceState.success(sanitized);
    unawaited(_saveWorkspaceIfCurrent(sanitized, generation));
  }

  Future<MemberRoleCasResult> compareAndSetMemberRole({
    required String userId,
    required String role,
  }) {
    return _tripRepository.compareAndSetMemberRole(
      tripId: _key.tripId,
      userId: userId,
      role: role,
    );
  }

  Future<MemberRoleReadResult> readMemberRole({required String userId}) {
    return _tripRepository.readMemberRole(tripId: _key.tripId, userId: userId);
  }

  Future<Result<void, Exception>> leaveTrip(String userId) async {
    if (userId != _key.userId) {
      return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
    }
    final result = await _tripRepository.leaveTrip(
      tripId: _key.tripId,
      userId: userId,
    );
    return result.when(
      success: (_) async {
        await _cacheStore.deleteWorkspaceCache(_key);
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  Future<Result<void, Exception>> deleteTrip() async {
    final result = await _tripRepository.deleteTrip(_key.tripId);
    return result.when(
      success: (_) async {
        await _cacheStore.deleteWorkspaceCache(_key);
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  Future<Result<void, Exception>> updateTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String baseCurrency,
    required String country,
    required String city,
    required String? existingCoverPath,
    required File? pickedImageFile,
    required bool isImageDeleted,
  }) async {
    final result = await _tripRepository.updateTrip(
      tripId: _key.tripId,
      title: title,
      startDate: startDate,
      endDate: endDate,
      baseCurrency: baseCurrency,
      country: country,
      city: city,
      existingCoverPath: existingCoverPath,
      pickedImageFile: pickedImageFile,
      isImageDeleted: isImageDeleted,
    );
    return result.when(
      success: (_) async {
        await loadWorkspace(_key.tripId);
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  Future<Result<String, Exception>> createTripInvite({required String role}) =>
      _tripRepository.createTripInvite(tripId: _key.tripId, role: role);

  Future<Result<void, Exception>> updateTreasurer({
    required String newTreasurerId,
    required String currentDescription,
  }) async {
    final result = await _tripRepository.updateTreasurer(
      tripId: _key.tripId,
      newTreasurerId: newTreasurerId,
      currentDescription: currentDescription,
    );
    return result.when(
      success: (_) async {
        await loadWorkspace(_key.tripId);
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  Future<Result<void, Exception>> addWishlistPlace({
    required String name,
    required String address,
    required String category,
    required String memo,
    required double lat,
    required double lng,
  }) async {
    final result = await _tripRepository.addWishlistPlace(
      tripId: _key.tripId,
      name: name,
      address: address,
      category: category,
      memo: memo,
      lat: lat,
      lng: lng,
    );
    return result.when(
      success: (_) async {
        await loadWorkspace(_key.tripId);
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }
}

final _viewerTripWorkspaceProvider = NotifierProvider.family<
  _ViewerTripWorkspaceViewModel,
  TripWorkspaceState,
  ViewerWorkspaceKey
>(_ViewerTripWorkspaceViewModel.new);

/// Public workspace controller. A UI caller selects only a trip; the active
/// viewer and the internal cache key are derived from the auth boundary.
class CurrentUserTripWorkspaceViewModel
    extends FamilyNotifier<TripWorkspaceState, String> {
  @override
  TripWorkspaceState build(String tripId) {
    final identity = ref.watch(currentWorkspaceViewerProvider);
    if (identity == null) {
      return const TripWorkspaceState.loading();
    }
    return ref.watch(
      _viewerTripWorkspaceProvider(
        ViewerWorkspaceKey(userId: identity.userId, tripId: tripId),
      ),
    );
  }

  String get tripId => arg;

  _ViewerTripWorkspaceViewModel? _delegate() {
    final identity = ref.read(currentWorkspaceViewerProvider);
    if (identity == null) {
      return null;
    }
    return ref.read(
      _viewerTripWorkspaceProvider(
        ViewerWorkspaceKey(userId: identity.userId, tripId: tripId),
      ).notifier,
    );
  }

  Result<T, Exception> _identityChanged<T>() =>
      Result.failure(Exception('로그인 세션이 만료되었습니다.'));

  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) {
    if (targetTripId != tripId) {
      return Future.value(Result.failure(Exception('여행 정보 요청이 올바르지 않습니다.')));
    }
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.loadWorkspace(targetTripId, includePhotos: includePhotos);
  }

  void replaceWorkspace(TripWorkspace workspace) {
    _delegate()?.replaceWorkspace(workspace);
  }

  Future<MemberRoleCasResult> compareAndSetMemberRole({
    required String userId,
    required String role,
  }) {
    final delegate = _delegate();
    if (delegate == null) {
      return Future.value(
        MemberRoleCasResult.terminal(Exception('로그인 세션이 만료되었습니다.')),
      );
    }
    return delegate.compareAndSetMemberRole(userId: userId, role: role);
  }

  Future<MemberRoleReadResult> readMemberRole({required String userId}) {
    final delegate = _delegate();
    if (delegate == null) {
      return Future.value(
        MemberRoleReadResult.terminal(Exception('로그인 세션이 만료되었습니다.')),
      );
    }
    return delegate.readMemberRole(userId: userId);
  }

  Future<Result<void, Exception>> leaveTrip(String userId) {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.leaveTrip(userId);
  }

  Future<Result<void, Exception>> deleteTrip() {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.deleteTrip();
  }

  Future<Result<void, Exception>> updateTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String baseCurrency,
    required String country,
    required String city,
    required String? existingCoverPath,
    required File? pickedImageFile,
    required bool isImageDeleted,
  }) {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.updateTrip(
          title: title,
          startDate: startDate,
          endDate: endDate,
          baseCurrency: baseCurrency,
          country: country,
          city: city,
          existingCoverPath: existingCoverPath,
          pickedImageFile: pickedImageFile,
          isImageDeleted: isImageDeleted,
        );
  }

  Future<Result<String, Exception>> createTripInvite({required String role}) {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.createTripInvite(role: role);
  }

  Future<Result<void, Exception>> updateTreasurer({
    required String newTreasurerId,
    required String currentDescription,
  }) {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.updateTreasurer(
          newTreasurerId: newTreasurerId,
          currentDescription: currentDescription,
        );
  }

  Future<Result<void, Exception>> addWishlistPlace({
    required String name,
    required String address,
    required String category,
    required String memo,
    required double lat,
    required double lng,
  }) {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.addWishlistPlace(
          name: name,
          address: address,
          category: category,
          memo: memo,
          lat: lat,
          lng: lng,
        );
  }
}

final currentUserTripWorkspaceProvider = NotifierProvider.family<
  CurrentUserTripWorkspaceViewModel,
  TripWorkspaceState,
  String
>(CurrentUserTripWorkspaceViewModel.new);

/// Lifecycle-bound memo derived from the current viewer's workspace state.
final currentUserWorkspaceMemoProvider = NotifierProvider.autoDispose
    .family<_CurrentUserWorkspaceMemo, WorkspaceMemo?, String>(
      _CurrentUserWorkspaceMemo.new,
    );

class _CurrentUserWorkspaceMemo
    extends AutoDisposeFamilyNotifier<WorkspaceMemo?, String> {
  final _retention = WorkspaceMemoRetention();

  @override
  WorkspaceMemo? build(String tripId) {
    final identity = ref.watch(currentWorkspaceViewerProvider);
    final state = ref.watch(currentUserTripWorkspaceProvider(tripId));
    return _retention.resolve(
      key:
          identity == null
              ? null
              : WorkspaceMemoRetentionKey(
                userId: identity.userId,
                generation: identity.generation,
                tripId: tripId,
              ),
      state: state,
    );
  }
}
