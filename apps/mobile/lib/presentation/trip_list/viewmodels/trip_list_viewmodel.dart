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

class TripListViewModel extends Notifier<TripListState> {
  late TripRepository _tripRepository;
  late DateTime Function() _now;
  var _requestSequence = 0;
  List<Trip>? _lastTrips;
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
    _pendingCacheWrite = null;
    final build = ++_requestSequence;
    ref.onDispose(() {
      _requestSequence++;
      _lastTrips = null;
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
    state = const TripListState.loading();

    bool current() =>
        request == _requestSequence &&
        ref.read(currentWorkspaceViewerProvider) == viewer;
    final result = await _tripRepository.listTrips();
    if (!current()) return;
    await result.when<Future<void>>(
      success: (trips) async {
        // Only the authoritative list can remove pictures of departed trips.
        TripPictures.shared?.keepOnlyTripsLater({for (final t in trips) t.id});
        state = _buildSuccessState(trips);
        if (viewer == null || !current()) return;
        _lastTrips = trips;
        _pendingCacheWrite = LocalCacheHelper.saveTripList(
          viewer.userId,
          trips,
          isCurrent:
              () =>
                  identical(_lastTrips, trips) &&
                  ref.read(currentWorkspaceViewerProvider) == viewer,
        );
      },
      failure: (error) async {
        final previous =
            viewer == null
                ? null
                : _lastTrips ??
                    await LocalCacheHelper.readTripList(viewer.userId);
        if (!current()) return;
        state =
            previous == null
                ? TripListState.error(
                  error.toString().replaceAll('Exception: ', ''),
                )
                : _buildSuccessState(previous, fromCache: true);
      },
    );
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
