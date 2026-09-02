import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import 'dart:convert';

import '../../../../core/util/storage_url.dart';

import '../../../../data/providers/auth_provider.dart';
import '../../../../data/providers/trip_provider.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';

class TripListViewModel extends Notifier<TripListState> {
  late TripRepository _tripRepository;

  @override
  TripListState build() {
    _tripRepository = ref.watch(tripRepositoryProvider);

    // 세션 복원보다 화면이 먼저 마운트되면 첫 조회가 빈 결과를 돌려준다.
    // 뷰어 정체성을 구독해 세션이 들어오면 자동으로 다시 조회한다.
    ref.watch(currentWorkspaceViewerProvider);

    Future.microtask(() => loadTrips());

    return const TripListState.initial();
  }

  // 여행 목록 로드 비즈니스 로직
  Future<void> loadTrips() async {
    state = const TripListState.loading();

    final result = await _tripRepository.listTrips();

    state = result.when(
      success: (trips) => _buildSuccessState(trips),
      failure:
          (error) => TripListState.error(
            error.toString().replaceAll('Exception: ', ''),
          ),
    );
  }

  TripListState _buildSuccessState(List<Trip> trips) {
    if (trips.isEmpty) {
      return const TripListState.success([], _emptyTrip, [], [], []);
    }

    final today = DateTime.now();
    final todayMidnight = DateTime(today.year, today.month, today.day);

    Trip? mainTrip;
    final liveTrips =
        trips.where((t) {
          final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
          final e = DateTime.tryParse(t.endDate) ?? todayMidnight;
          return (todayMidnight.isAfter(s) ||
                  todayMidnight.isAtSameMomentAs(s)) &&
              (todayMidnight.isBefore(e) || todayMidnight.isAtSameMomentAs(e));
        }).toList();

    if (liveTrips.isNotEmpty) {
      mainTrip = liveTrips.first;
    } else {
      final upcomingTrips =
          trips.where((t) {
            final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
            return s.isAfter(todayMidnight);
          }).toList();

      if (upcomingTrips.isNotEmpty) {
        upcomingTrips.sort((a, b) => a.startDate.compareTo(b.startDate));
        mainTrip = upcomingTrips.first;
      }
    }

    mainTrip ??= _emptyTrip;

    final upcomingList =
        trips.where((t) {
          if (t.id == mainTrip?.id) return false;
          final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
          return s.isAfter(todayMidnight);
        }).toList();
    upcomingList.sort((a, b) => a.startDate.compareTo(b.startDate));

    final pastList =
        trips.where((t) {
          if (t.id == mainTrip?.id) return false;
          final e = DateTime.tryParse(t.endDate) ?? todayMidnight;
          return e.isBefore(todayMidnight);
        }).toList();
    pastList.sort((a, b) => b.endDate.compareTo(a.endDate));

    final precacheImageUrls = _computePrecacheUrls([
      mainTrip,
      ...upcomingList.take(2),
      ...pastList.take(2),
    ]);

    return TripListState.success(
      trips,
      mainTrip,
      upcomingList,
      pastList,
      precacheImageUrls,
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
          final resolved = toPublicStorageUrl(
            parsed['coverImageUrl'] as String?,
          );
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

  String? _extractInviteToken(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final match = RegExp(
      r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
    ).firstMatch(trimmed);
    return match?.group(0) ?? trimmed;
  }
}

// Riverpod NotifierProvider 정의
final tripListViewModelProvider =
    NotifierProvider<TripListViewModel, TripListState>(() {
      return TripListViewModel();
    });
