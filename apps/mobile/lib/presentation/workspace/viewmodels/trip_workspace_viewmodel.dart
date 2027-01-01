import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_cover_cache.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

final workspaceCacheStoreProvider = Provider<WorkspaceCacheStore>(
  (ref) => const LocalWorkspaceCacheStore(),
);

typedef _WorkspaceResult = Result<TripWorkspace, Exception>;

/// 홈에 쓰이는 자료. 저장본은 이것을 모두 서버에서 읽은 뒤에만 새로 적는다.
const _homeSections = {
  WorkspaceSection.metadata,
  WorkspaceSection.members,
  WorkspaceSection.places,
  WorkspaceSection.schedules,
  WorkspaceSection.votes,
};

enum WorkspaceRemoval {
  left('여행에서 나갔어요.'),
  deleted('여행이 삭제됐어요.');

  const WorkspaceRemoval(this.message);
  final String message;
}

class WorkspaceReadStatus {
  const WorkspaceReadStatus({
    this.loaded = const {},
    this.failed = const {},
    this.saved = false,
    this.unavailable = false,
    this.removal,
  });
  final Set<WorkspaceSection> loaded;
  final Set<WorkspaceSection> failed;
  final bool saved;

  /// 서버가 더는 볼 수 없는 여행이라고 답했다.
  final bool unavailable;
  final WorkspaceRemoval? removal;
  bool get photosLoaded => loaded.contains(WorkspaceSection.photos);

  /// 읽지 못하면 다른 것도 고치지 못하게 하는 자료. 사진은 경비나 살 것을 고칠 때
  /// 근거로 쓰지 않으므로, 사진을 읽지 못했다고 나머지까지 막지 않는다.
  Set<WorkspaceSection> get blocking =>
      failed.difference(const {WorkspaceSection.photos});
  bool get readOnly => loaded.isEmpty || blocking.isNotEmpty;
  bool canWrite(WorkspaceSection section) =>
      !readOnly && loaded.contains(section) && !failed.contains(section);
  bool get savedButRefreshFailed => saved && failed.isNotEmpty;
}

final workspaceReadStatusProvider = StateProvider.family<WorkspaceReadStatus, String>(
  (ref, tripId) {
    ref.watch(currentWorkspaceViewerProvider);
    return const WorkspaceReadStatus();
  },
);

class _ViewerTripWorkspaceViewModel
    extends FamilyNotifier<TripWorkspaceState, ViewerWorkspaceKey> {
  late TripRepository _tripRepository;
  late WorkspaceCacheStore _cacheStore;
  int _revision = 0;
  int _writeSequence = 0;
  Future<_WorkspaceResult>? _loading;
  final _sections = <WorkspaceSection, Future<_WorkspaceResult>>{};
  final _tickets = <WorkspaceSection, int>{};
  int? _explicitExpenseTicket;
  final _loaded = <WorkspaceSection>{};
  final _failed = <WorkspaceSection>{};
  final _committed = <WorkspaceSection>{};
  final _pendingWrites = <WorkspaceSection>{};
  bool _unavailable = false;
  bool _alive = false;

  int _resetRequests() {
    _loading = null;
    _sections.clear();
    _tickets.clear();
    _writeSequence++;
    return ++_revision;
  }

  void _publishStatus({WorkspaceRemoval? removal}) {
    ref.read(workspaceReadStatusProvider(_key.tripId).notifier).state =
        WorkspaceReadStatus(
          loaded: Set.unmodifiable(_loaded),
          failed: Set.unmodifiable(_failed),
          saved: _committed.intersection(_failed).isNotEmpty,
          unavailable: _unavailable,
          removal: removal,
        );
  }

  @override
  TripWorkspaceState build(ViewerWorkspaceKey key) {
    final revision = _resetRequests();
    _loaded.clear();
    _failed.clear();
    _committed.clear();
    _pendingWrites.clear();
    _unavailable = false;
    _alive = true;
    ref.onDispose(() {
      _alive = false;
      _resetRequests();
    });
    _tripRepository = ref.watch(tripRepositoryProvider);
    _cacheStore = ref.watch(workspaceCacheStoreProvider);
    final identity = ref.watch(currentWorkspaceViewerProvider);
    if (!_matchesKey(identity)) {
      return const TripWorkspaceState.loading();
    }

    final generation = identity!.generation;
    ref.onDispose(_tripRepository.observeCommits((section, trip, expense) {
      if (trip != null && trip != key.tripId) return;
      if (expense != null && state.whenOrNull(
        success: (w) => w.expenses.any((e) => e.id == expense),
      ) != true) {
        return;
      }
      if (_currentGeneration() != generation) return;
      // Old callers follow their successful write with loadWorkspace(). Keep
      // that API, but scope its read to the acknowledged mutation.
      _pendingWrites.add(section);
      _markWritten({section});
    }));
    Future.microtask(() {
      if (_isCurrent(generation, revision)) {
        unawaited(ensureWorkspace());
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

  bool _isCurrent(int generation, int revision) =>
      revision == _revision && _currentGeneration() == generation;

  Result<T, Exception> _identityChanged<T>() =>
      Result.failure(Exception('로그인 사용자가 변경됐어요.'));

  Set<WorkspaceSection> _needed(Set<WorkspaceSection> requested) => {
    for (final section in requested)
      if (!_loaded.contains(section) ||
          _failed.contains(section) ||
          _sections.containsKey(section))
        section,
  };

  Future<_WorkspaceResult> ensureSections(Set<WorkspaceSection> requested) {
    if (_currentGeneration() == null) return Future.value(_identityChanged());
    final current = state.whenOrNull(success: (w) => w);
    final missing = _needed(requested);
    if (current != null && missing.isEmpty && _loading == null) {
      return Future.value(Result.success(current));
    }
    return refreshSections(missing, reuse: true);
  }

  /// Stale-while-revalidate loading scoped to one immutable viewer/trip key.
  Future<_WorkspaceResult> ensureWorkspace({bool homeOnly = false}) {
    final needed = WorkspaceSection.values.toSet()..remove(WorkspaceSection.photos);
    if (homeOnly) {
      needed.removeAll({WorkspaceSection.shopping, WorkspaceSection.expenses});
    }
    // A cached seed may be visible but never contributes to _loaded. Once
    // there is a base, repair only requested sections against the latest
    // in-memory value; unrelated failures must not trigger a disk reload.
    if (_loading != null || state.whenOrNull(success: (_) => true) == true) {
      return ensureSections(needed);
    }
    final generation = _currentGeneration();
    if (generation == null) return Future.value(_identityChanged());
    final revision = _resetRequests();
    return _loading = _load(_key.tripId, false, generation, revision, homeOnly: homeOnly)
        .whenComplete(() {
          if (_revision == revision) _loading = null;
        });
  }

  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) {
    if (targetTripId != _key.tripId) {
      return Future.value(Result.failure(Exception('여행 정보 요청이 올바르지 않아요.')));
    }
    final generation = _currentGeneration();
    if (generation == null) {
      return Future.value(_identityChanged());
    }
    if (_pendingWrites.isNotEmpty) {
      final changes = _pendingWrites.toSet();
      _pendingWrites.clear();
      // The commit already invalidated these readers synchronously.
      return refreshSections(changes, reuse: true);
    }
    _invalidateSettlement();
    final revision = _resetRequests();
    return _loading = _load(targetTripId, includePhotos, generation, revision,
        authoritative: true)
        .whenComplete(() {
          if (_revision == revision) _loading = null;
        });
  }

  Future<_WorkspaceResult> _load(
    String targetTripId, bool includePhotos, int generation, int revision, {
    bool homeOnly = false,
    bool authoritative = false,
  }) async {
    final requested = WorkspaceSection.values.toSet();
    if (!includePhotos) requested.remove(WorkspaceSection.photos);
    if (homeOnly) {
      requested.removeAll({WorkspaceSection.expenses, WorkspaceSection.shopping});
    }
    bool isCurrent() => _isCurrent(generation, revision);
    Result<TripWorkspace, Exception> superseded() =>
        Result.failure(Exception('여행 정보 요청이 취소됐어요.'));

    final current = state.whenOrNull(success: (w) => w);

    final cachedRaw = await _cacheStore.readWorkspaceCache(_key);
    if (!isCurrent()) {
      return superseded();
    }
    // 재초대로 같은 여행을 다시 연 경우 첫 서버 응답보다 먼저 탈퇴 표시를 지운다.
    if (ref.read(workspaceReadStatusProvider(targetTripId)).removal != null) {
      _publishStatus();
    }
    final cachedWorkspace =
        cachedRaw == null || cachedRaw.trip.id != targetTripId
            ? null
            : LocalCacheHelper.cacheableWorkspace(
              workspace: cachedRaw,
              viewerId: _key.userId,
            );

    if (current == null) {
      state =
          cachedWorkspace == null
              ? const TripWorkspaceState.loading()
              : TripWorkspaceState.success(cachedWorkspace);
    }

    final result = homeOnly || authoritative
        ? await _tripRepository.getWorkspaceSections(targetTripId, requested,
            base: current ?? cachedWorkspace, current: isCurrent,
            completeExpenses: authoritative ? _completeExpenses : null)
        : await _tripRepository.getTripWorkspace(
            targetTripId, includePhotos: includePhotos,
          );
    if (!isCurrent()) {
      return superseded();
    }

    return result.when(
      success: (workspace) async {
        if (workspace.trip.id != targetTripId) {
          _failed.addAll(requested);
          _publishStatus();
          return Result.failure(Exception('여행 정보가 일치하지 않아요.'));
        }
        final sanitizedWorkspace = LocalCacheHelper.cacheableWorkspace(
          workspace: workspace,
          viewerId: _key.userId,
        );
        final hydratedWorkspace = _preservePhotosForPartialLoad(
          workspace: sanitizedWorkspace,
          cachedWorkspace: cachedWorkspace,
          includePhotos: includePhotos,
        );
        _loaded.addAll(requested);
        _failed.removeAll(requested);
        _committed.removeAll(requested);
        _unavailable = false;
        _publishStatus();
        state = TripWorkspaceState.success(hydratedWorkspace);
        if (includePhotos || homeOnly) {
          await _cacheStore.saveWorkspaceCache(
            _key,
            hydratedWorkspace,
            isCurrent: isCurrent,
          );
        }
        if (!isCurrent()) return superseded();
        return Result.success(hydratedWorkspace);
      },
      failure: (error) {
        if (error is TripUnavailable) return _close(error);
        _failed.addAll(requested);
        _publishStatus();
        if (cachedWorkspace == null && current == null) {
          state = TripWorkspaceState.error(
            error.toString().replaceAll('Exception: ', ''),
          );
        }
        return Result.failure(error);
      },
    );
  }

  /// 저장본이나 보던 화면이 남아 있어도, 더는 볼 수 없는 여행은 보여 주지 않는다.
  Future<_WorkspaceResult> _close(TripUnavailable error) async {
    // 함께 읽던 자료의 답과 저장도 버린다. 빈 목록이 정상 결과로 남지 않게 한다.
    _resetRequests();
    _loaded.clear();
    _committed.clear();
    _pendingWrites.clear();
    _failed
      ..clear()
      ..addAll(_homeSections);
    _unavailable = true;
    _publishStatus();
    state = TripWorkspaceState.error('$error');
    await _cacheStore.deleteWorkspaceCache(_key);
    return Result.failure(error);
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
    final preservedPhotos = currentPhotos ?? cachedWorkspace?.photos ?? const <Photo>[];

    return preservedPhotos.isEmpty
        ? workspace
        : workspace.copyWith(photos: preservedPhotos);
  }

  void replaceWorkspace(TripWorkspace workspace) {
    final generation = _currentGeneration();
    if (generation == null || workspace.trip.id != _key.tripId) {
      return;
    }
    final revision = _resetRequests();
    final sanitized = LocalCacheHelper.cacheableWorkspace(
      workspace: workspace,
      viewerId: _key.userId,
    );
    state = TripWorkspaceState.success(sanitized);
    if (_loaded.isEmpty || _loaded.containsAll(_homeSections)) {
      final write = ++_writeSequence;
      unawaited(
        _cacheStore.saveWorkspaceCache(
          _key,
          sanitized,
          isCurrent: () => write == _writeSequence && _isCurrent(generation, revision),
        ),
      );
    }
  }

  /// 저장본만 보이고 아직 서버에서 읽지 못한 홈 자료. 실패한 것은 사용자가 다시
  /// 조회한다.
  Set<WorkspaceSection> get _unreadHome =>
      _homeSections.difference(_loaded).difference(_failed);

  void _invalidateSettlement() {
    ref.invalidate(settlementProvider(_key.tripId));
    ref.invalidate(tripCurrencyRevisionProvider(_key.tripId));
  }

  void _markWritten(Set<WorkspaceSection> requested) {
    _committed.addAll(requested);
    if (requested.contains(WorkspaceSection.expenses) ||
        requested.contains(WorkspaceSection.members)) {
      _invalidateSettlement();
    }
    if (requested.contains(WorkspaceSection.members) ||
        requested.contains(WorkspaceSection.metadata)) {
      ref.invalidate(myPageStatsProvider);
      ref.invalidate(tripCoverRevisionProvider(_key.tripId));
    }
    if (_loading != null) _resetRequests();
    _writeSequence++;
    for (final section in requested) {
      _sections.remove(section);
      _tickets.remove(section);
      _loaded.remove(section);
    }
    _publishStatus();
  }

  Future<_WorkspaceResult> refreshSections(
    Set<WorkspaceSection> requested, {
    bool afterWrite = false,
    bool reuse = false,
  }) async {
    final generation = _currentGeneration();
    if (generation == null) return _identityChanged();
    _pendingWrites.removeAll(requested);
    const expenses = WorkspaceSection.expenses;
    // 저장 후 실패한 경비는 본문과 공통 안내에서 같은 복구를 요청할 수 있다.
    // 일반 조회 실패는 기존대로 새 요청으로 진행 중인 읽기를 대체한다.
    final sameRefresh = _sections.containsKey(expenses) &&
        _tickets[expenses] == _explicitExpenseTicket &&
        (!_failed.contains(expenses) || _committed.contains(expenses));
    if (afterWrite) {
      _markWritten(requested);
    } else if (!reuse && requested.contains(expenses) && !sameRefresh) {
      // A user refresh is a new read barrier even if a previous ensure/retry
      // is held on a page. Never join its cursor or reuse its published rows.
      _invalidateSettlement();
      if (_loading != null) _resetRequests();
      _sections.remove(expenses);
      _tickets.remove(expenses);
      _loaded.remove(expenses);
      _writeSequence++;
      _publishStatus();
    } else if (_loading case final pending?) {
      final revision = _revision;
      final result = await pending;
      if (!_isCurrent(generation, revision)) {
        // 기다리던 홈 읽기가 다른 수정 때문에 취소됐으면 요청한 것을 이어서 읽는다.
        final showing = state.whenOrNull(success: (_) => true) == true;
        return _alive && showing && _currentGeneration() == generation
            ? ensureSections(requested)
            : _identityChanged();
      }
      if (result is Failure) {
        // 홈을 기다리다 읽지 못한 탭도 재시도 대상이다. 이미 방문한 탭은
        // 다시 눌러도 최초 조회를 시작하지 않는다.
        _failed.addAll(requested.difference(_loaded));
        _publishStatus();
        return result;
      }
      requested = _needed(requested);
      if (requested.isEmpty) return result;
    }
    final base = state.whenOrNull(success: (w) => w);
    if (base == null) {
      final home = ensureWorkspace(homeOnly: true);
      final revision = _revision;
      final result = await home;
      if (!_isCurrent(generation, revision)) return _identityChanged();
      if (result is Failure) return result;
      return ensureSections(requested);
    }
    final revision = _revision;
    Future<_WorkspaceResult> read(WorkspaceSection section) =>
        _sections.putIfAbsent(section, () {
          final ticket = _tickets[section] = ++_ticket;
          if (section == expenses && !reuse && !afterWrite) {
            _explicitExpenseTicket = ticket;
          }
          bool current() => _tickets[section] == ticket && _isCurrent(generation, revision);
          return _readSection(section, base, current).whenComplete(() {
            if (current()) _sections.remove(section);
          });
        });
    final asked = [for (final section in requested) read(section)];
    // 저장본을 보는 동안 고치면 홈을 읽던 요청이 취소된다. 남은 홈도 이어 읽어
    // 옛 내용이 새것처럼 남지 않게 하되, 부른 쪽을 기다리게 하지는 않는다.
    for (final section in _unreadHome.difference(requested)) {
      unawaited(read(section));
    }
    final reads = await Future.wait(asked);
    if (!_isCurrent(generation, revision)) return _identityChanged();
    for (final result in reads) {
      if (result is Failure<TripWorkspace, Exception>) return result;
    }
    return Result.success(state.whenOrNull(success: (w) => w)!);
  }

  int _ticket = 0;

  Future<List<Expense>> _completeExpenses() async {
    final result = await ref.read(settlementProvider(_key.tripId).notifier).loadAll();
    final data = result.asData?.value;
    if (data == null || !data.current || !data.complete) {
      throw Exception('경비 전체를 확인할 수 없어요. 다시 시도해 주세요.');
    }
    return [for (final row in data.rows) row.expense];
  }

  Future<_WorkspaceResult> _readSection(
    WorkspaceSection section, TripWorkspace base, bool Function() current,
  ) async {
    final result = await _tripRepository.getWorkspaceSections(
      _key.tripId, {section}, base: base, current: current,
      completeExpenses: section == WorkspaceSection.expenses ? _completeExpenses : null,
    );
    if (!current()) return _identityChanged();
    return result.when(
      failure: (error) {
        if (error is TripUnavailable) return _close(error);
        _failed.add(section);
        _publishStatus();
        return Result.failure(error);
      },
      success: (fresh) async {
        final latest = state.whenOrNull(success: (w) => w)!;
        // Other sections may have advanced while this one was in flight.
        final merged = switch (section) {
          WorkspaceSection.metadata => latest.copyWith(trip: fresh.trip),
          WorkspaceSection.members => latest.copyWith(members: fresh.members),
          WorkspaceSection.places => latest.copyWith(places: fresh.places),
          WorkspaceSection.schedules => latest.copyWith(schedules: fresh.schedules),
          WorkspaceSection.expenses => latest.copyWith(expenses: fresh.expenses),
          WorkspaceSection.votes => latest.copyWith(scheduleVotes: fresh.scheduleVotes),
          WorkspaceSection.photos => latest.copyWith(photos: fresh.photos),
          WorkspaceSection.shopping => latest.copyWith(shoppingItems: fresh.shoppingItems),
        };
        final sanitized = LocalCacheHelper.cacheableWorkspace(
          workspace: merged,
          viewerId: _key.userId,
        );
        _loaded.add(section);
        _failed.remove(section);
        _committed.remove(section);
        _publishStatus();
        state = TripWorkspaceState.success(sanitized);
        // 저장본으로는 홈만 보여 준다. 홈에 없는 자료를 읽었다고 다시 적지 않는다.
        if (_homeSections.contains(section) && _unreadHome.isEmpty &&
                _failed.intersection(_homeSections).isEmpty ||
            _loaded.length == WorkspaceSection.values.length && _failed.isEmpty) {
          final sequence = ++_writeSequence;
          await _cacheStore.saveWorkspaceCache(
            _key, sanitized,
            isCurrent: () => sequence == _writeSequence && current(),
          );
        }
        if (!current()) return _identityChanged();
        return Result.success(sanitized);
      },
    );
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
    final generation = _currentGeneration();
    if (generation == null || userId != _key.userId) {
      return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
    }
    final result = await _tripRepository.leaveTrip(
      tripId: _key.tripId,
      userId: userId,
    );
    return _finishRemoval(result, generation, WorkspaceRemoval.left);
  }

  Future<Result<void, Exception>> deleteTrip() async {
    final generation = _currentGeneration();
    if (generation == null) return _identityChanged();
    final result = await _tripRepository.deleteTrip(_key.tripId);
    return _finishRemoval(result, generation, WorkspaceRemoval.deleted);
  }

  Future<Result<void, Exception>> _finishRemoval(
    Result<void, Exception> result,
    int generation,
    WorkspaceRemoval removal,
  ) async {
    if (_currentGeneration() != generation) return _identityChanged();
    return result.when(
      success: (_) async {
        _resetRequests();
        _loaded.clear();
        _committed.clear();
        _failed.clear();
        _pendingWrites.clear();
        _publishStatus(removal: removal);
        ref.invalidate(myPageStatsProvider);
        ref.invalidate(settlementProvider(_key.tripId));
        ref.invalidate(tripCurrencyRevisionProvider(_key.tripId));
        ref.invalidate(tripCoverRevisionProvider(_key.tripId));
        state = const TripWorkspaceState.initial();
        await _cacheStore.deleteWorkspaceCache(_key);
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  /// Server-merged metadata edit; base currency, destinations and every
  /// description key outside the patch are preserved.
  Future<Result<void, Exception>> patchTripMetadata(
    TripMetadataPatch patch,
  ) async {
    final generation = _currentGeneration();
    if (generation == null) return _identityChanged();
    if (!ref
        .read(workspaceReadStatusProvider(_key.tripId))
        .canWrite(WorkspaceSection.metadata)) {
      return Result.failure(Exception('여행 정보를 새로고침한 뒤 수정해 주세요.'));
    }
    final result = await ref
        .read(tripMetadataRepositoryProvider)
        .patchTripMetadata(tripId: _key.tripId, patch: patch);
    return result.when(
      success: (_) async {
        if (_currentGeneration() != generation) return _identityChanged<void>();
        if (patch is TripDetailsPatch && ref.exists(tripListViewModelProvider)) {
          unawaited(ref.read(tripListViewModelProvider.notifier).loadTrips());
        }
        await refreshSections({WorkspaceSection.metadata}, afterWrite: true);
        return const Result.success(null);
      },
      failure: Result.failure,
    );
  }

  Future<Result<String, Exception>> createTripInvite({required String role}) =>
      _tripRepository.createTripInvite(tripId: _key.tripId, role: role);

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
        await refreshSections({WorkspaceSection.places, WorkspaceSection.schedules},
            afterWrite: true);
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

  Future<Result<TripWorkspace, Exception>> ensureWorkspace() =>
      _delegate()?.ensureWorkspace() ?? Future.value(_identityChanged());

  /// Call synchronously when mounting the home before the deferred full
  /// compatibility load. Unvisited collections are not empty server results.
  Future<Result<TripWorkspace, Exception>> ensureHome() =>
      _delegate()?.ensureWorkspace(homeOnly: true) ?? Future.value(_identityChanged());

  Future<Result<TripWorkspace, Exception>> ensureSections(
    Set<WorkspaceSection> sections,
  ) => _delegate()?.ensureSections(sections) ?? Future.value(_identityChanged());

  Future<Result<TripWorkspace, Exception>> refreshSections(
    Set<WorkspaceSection> sections, {
    bool afterWrite = false,
  }) => _delegate()?.refreshSections(sections, afterWrite: afterWrite) ??
      Future.value(_identityChanged());

  Future<Result<TripWorkspace, Exception>> ensurePhotos() {
    return ensureSections({WorkspaceSection.photos});
  }

  Future<Result<TripWorkspace, Exception>> retryFailedReads() {
    final failed = ref.read(workspaceReadStatusProvider(tripId)).failed;
    return failed.isEmpty ? ensureWorkspace() : refreshSections(failed);
  }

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
      Result.failure(Exception('로그인 세션이 만료됐어요.'));

  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) {
    if (targetTripId != tripId) {
      return Future.value(Result.failure(Exception('여행 정보 요청이 올바르지 않아요.')));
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
        MemberRoleCasResult.terminal(Exception('로그인 세션이 만료됐어요.')),
      );
    }
    return delegate.compareAndSetMemberRole(userId: userId, role: role);
  }

  Future<MemberRoleReadResult> readMemberRole({required String userId}) {
    final delegate = _delegate();
    if (delegate == null) {
      return Future.value(
        MemberRoleReadResult.terminal(Exception('로그인 세션이 만료됐어요.')),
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

  Future<Result<void, Exception>> patchTripMetadata(TripMetadataPatch patch) {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.patchTripMetadata(patch);
  }

  Future<Result<String, Exception>> createTripInvite({required String role}) {
    final delegate = _delegate();
    return delegate == null
        ? Future.value(_identityChanged())
        : delegate.createTripInvite(role: role);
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
