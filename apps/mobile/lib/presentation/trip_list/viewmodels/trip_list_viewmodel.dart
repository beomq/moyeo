import 'dart:async';

import 'package:moyeo/core/util/trip_pictures.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/util/native_invite_link.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import 'dart:convert';

import '../../../../core/util/storage_url.dart';

import '../../../../data/providers/auth_provider.dart';
import '../../../../data/providers/trip_provider.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';

/// 여행 분류의 기준이 되는 현재 시각. 테스트는 고정 시각으로 대체한다.
final tripListClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// 서버에 목록을 묻는 중이다. 답이 오기 전에는 저장한 목록을 두고 새로 불러오지
/// 못했다고 하지 않는다.
final tripListRefreshingProvider = StateProvider<bool>((ref) => false);

class TripListViewModel extends Notifier<TripListState> {
  late TripRepository _tripRepository;
  late DateTime Function() _now;
  var _requestSequence = 0;
  List<Trip>? _lastTrips;
  // 나가거나 지운 여행. 새 목록을 받기 전에 저장본에서 되살아나지 않게 한다.
  final _removedTrips = <String>{};
  Future<void>? _pendingCacheWrite;

  // 목록을 받은 뒤 화면 전환은 저장을 기다리지 않는다.
  Future<void>? get pendingCacheWrite => _pendingCacheWrite;

  @override
  TripListState build() {
    _tripRepository = ref.watch(tripRepositoryProvider);
    _now = ref.watch(tripListClockProvider);

    // 세션 복원보다 화면이 먼저 마운트되면 첫 조회가 빈 결과를 돌려준다.
    // 뷰어 정체성을 구독해 세션이 들어오면 자동으로 다시 조회한다.
    ref.watch(currentWorkspaceViewerProvider);
    // 뷰어가 바뀌면 진행 중이던 이전 요청은 모두 무효다.
    _lastTrips = null;
    _removedTrips.clear();
    _pendingCacheWrite = null;
    final build = ++_requestSequence;
    ref.onDispose(() {
      _requestSequence++;
      _lastTrips = null;
      _pendingCacheWrite = null;
    });
    Future.microtask(() {
      if (_requestSequence == build) loadTrips();
    });

    return const TripListState.initial();
  }

  // 여행 목록 로드 비즈니스 로직. 가장 마지막 요청이면서 같은 뷰어 세대의 응답만
  // 상태에 반영한다. 늦게 도착한 이전 계정·이전 요청의 응답은 버린다.
  Future<void> loadTrips() async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final request = ++_requestSequence;
    final refreshing = ref.read(tripListRefreshingProvider.notifier);
    refreshing.state = true;

    bool current() =>
        request == _requestSequence &&
        ref.read(currentWorkspaceViewerProvider) == viewer;
    var answered = false;
    // 보던 목록이 있으면 새 목록이 올 때까지 그대로 둔다.
    if (state.whenOrNull(success: (_, _, _, _, _, _, _) => true) != true) {
      state = const TripListState.loading();
      if (viewer != null) {
        unawaited(_showSaved(viewer.userId, () => current() && !answered));
      }
    }
    final result = await _tripRepository.listTrips();
    answered = true;
    if (!current()) return;
    await result.when<Future<void>>(
      success: (trips) async {
        refreshing.state = false;
        // Only the authoritative list can remove pictures of departed trips.
        TripPictures.shared?.keepOnlyTripsLater({for (final t in trips) t.id});
        state = _buildSuccessState(trips);
        if (viewer == null || !current()) return;
        _saveList(viewer, trips);
      },
      failure: (error) async {
        final previous =
            viewer == null
                ? null
                : _lastTrips ?? await _readSaved(viewer.userId);
        if (!current()) return;
        refreshing.state = false;
        state =
            previous == null
                ? TripListState.error(
                  error.toString().replaceFirst(RegExp('^Exception: '), ''),
                )
                : _buildSuccessState(previous, fromCache: true);
      },
    );
  }

  void _saveList(WorkspaceViewerIdentity viewer, List<Trip> trips) {
    _lastTrips = trips;
    _pendingCacheWrite = LocalCacheHelper.saveTripList(
      viewer.userId,
      trips,
      isCurrent:
          () =>
              identical(_lastTrips, trips) &&
              ref.read(currentWorkspaceViewerProvider) == viewer,
    );
  }

  Future<List<Trip>?> _readSaved(String userId) async {
    // 바로 여행에 들어가 나간 경우, 파일을 고치는 읽기와 경합하지 않는다.
    if (_removedTrips.isNotEmpty) await _pendingCacheWrite;
    return (await LocalCacheHelper.readTripList(
      userId,
    ))?.where((trip) => !_removedTrips.contains(trip.id)).toList();
  }

  Future<void> _showSaved(String userId, bool Function() waiting) async {
    final saved = await _readSaved(userId);
    // 저장본이 비었어도 그새 초대받았을 수 있으니 여행이 없다고 하지 않는다.
    if (saved == null || saved.isEmpty || !waiting()) return;
    state = _buildSuccessState(saved, fromCache: true);
  }

  /// 나가거나 지운 여행을 새 목록을 기다리지 않고 바로 뺀다.
  void removeTrip(String tripId) {
    _removedTrips.add(tripId);
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final shown = state.whenOrNull(
      success: (trips, _, _, _, _, _, fromCache) => (trips, fromCache),
    );
    final known = _lastTrips ?? shown?.$1;
    if (known != null) {
      final kept = known.where((trip) => trip.id != tripId).toList();
      if (viewer != null) _saveList(viewer, kept);
      if (shown != null) {
        state = _buildSuccessState(kept, fromCache: shown.$2);
      }
      return;
    }
    if (viewer == null) return;

    // 목록을 거치지 않고 여행을 연 경우다. 새 목록이나 다른 계정으로
    // 바뀌었다면 먼저 시작한 파일 읽기로 덮지 않는다.
    late final Future<void> removal;
    removal = LocalCacheHelper.readTripList(viewer.userId).then((saved) async {
      if (saved == null ||
          _pendingCacheWrite != removal ||
          ref.read(currentWorkspaceViewerProvider) != viewer) {
        return;
      }
      _saveList(viewer, [
        for (final trip in saved)
          if (!_removedTrips.contains(trip.id)) trip,
      ]);
      await _pendingCacheWrite;
    });
    _pendingCacheWrite = removal;
  }

  TripListState _buildSuccessState(List<Trip> trips, {bool fromCache = false}) {
    if (trips.isEmpty) {
      return TripListState.success(
        const [],
        _emptyTrip,
        const [],
        const [],
        const [],
        fromCache: fromCache,
      );
    }

    final today = _now();
    final todayMidnight = DateTime(today.year, today.month, today.day);

    // 모든 여행은 정확히 한 구간에만 속한다. 날짜를 읽지 못하면 오늘로 본다.
    final live = <Trip>[];
    final upcoming = <Trip>[];
    final past = <Trip>[];
    for (final trip in trips) {
      final start = DateTime.tryParse(trip.startDate) ?? todayMidnight;
      final end = DateTime.tryParse(trip.endDate) ?? todayMidnight;
      if (start.isAfter(todayMidnight)) {
        upcoming.add(trip);
      } else if (end.isBefore(todayMidnight)) {
        past.add(trip);
      } else {
        live.add(trip);
      }
    }

    int byStartThenId(Trip a, Trip b) {
      final byStart = a.startDate.compareTo(b.startDate);
      return byStart != 0 ? byStart : a.id.compareTo(b.id);
    }

    live.sort(byStartThenId);
    upcoming.sort(byStartThenId);
    past.sort((a, b) {
      final byEnd = b.endDate.compareTo(a.endDate);
      return byEnd != 0 ? byEnd : a.id.compareTo(b.id);
    });

    // 진행 중 첫 건, 없으면 예정 첫 건만 대표로 올린다.
    final Trip mainTrip;
    if (live.isNotEmpty) {
      mainTrip = live.removeAt(0);
    } else if (upcoming.isNotEmpty) {
      mainTrip = upcoming.removeAt(0);
    } else {
      mainTrip = _emptyTrip;
    }

    final precacheImageUrls = _computePrecacheUrls([
      mainTrip,
      ...live.take(2),
      ...upcoming.take(2),
      ...past.take(2),
    ]);

    return TripListState.success(
      trips,
      mainTrip,
      upcoming,
      past,
      precacheImageUrls,
      ongoingList: live,
      fromCache: fromCache,
    );
  }

  static const Trip _emptyTrip = Trip(
    id: '',
    title: '',
    startDate: '',
    endDate: '',
    description: '',
    baseCurrency: '',
  );

  String? _extractCoverImageUrl(Trip trip) {
    try {
      if (trip.description.startsWith('{')) {
        final parsed = jsonDecode(trip.description);
        if (parsed is Map && parsed.containsKey('coverImageUrl')) {
          if (tripObjectPath(parsed['coverImageUrl'] as String? ?? '') !=
              null) {
            return null;
          }
          final resolved = pictureRef(parsed['coverImageUrl'] as String?);
          if (resolved.isNotEmpty) return resolved;
        }
      }
    } catch (_) {}
    return null;
  }

  List<String> _computePrecacheUrls(List<Trip> trips) {
    return trips.map(_extractCoverImageUrl).whereType<String>().toList();
  }

  Future<Result<List<TripMember>, Exception>> loadTripMembers(String tripId) {
    return _tripRepository.listAcceptedTripMembers(tripId);
  }

  Future<Result<String, Exception>> acceptTripInvite(String input) {
    final token = _extractInviteToken(input);
    if (token == null) {
      return Future.value(Result.failure(Exception('초대 코드 형식이 올바르지 않습니다.')));
    }
    return _tripRepository.acceptTripInvite(token);
  }

  Future<Result<String, Exception>> createTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  }) {
    return _tripRepository.createTripWithOwner(
      title: title,
      startDate: startDate,
      endDate: endDate,
      country: country,
      city: city,
      currency: currency,
    );
  }

  String? _extractInviteToken(String input) => parseInviteInput(input)?.token;
}

// Riverpod NotifierProvider 정의
final tripListViewModelProvider =
    NotifierProvider<TripListViewModel, TripListState>(() {
      return TripListViewModel();
    });
