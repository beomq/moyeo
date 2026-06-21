import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';

class TripListViewModel extends Notifier<TripListState> {
  late final TripRepository _tripRepository;

  @override
  TripListState build() {
    _tripRepository = sl<TripRepository>();

    // 빌드 직후 프레임에서 비동기로 여행 목록 로드 시작
    Future.microtask(() => loadTrips());

    return const TripListState.initial();
  }

  // 여행 목록 로드 비즈니스 로직
  Future<void> loadTrips() async {
    state = const TripListState.loading();

    final result = await _tripRepository.listTrips();

    state = result.when(
      success: (trips) => TripListState.success(trips),
      failure:
          (error) => TripListState.error(
            error.toString().replaceAll('Exception: ', ''),
          ),
    );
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
