import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'trip_list_state.dart';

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
      failure: (error) => TripListState.error(error.toString().replaceAll('Exception: ', '')),
    );
  }
}

// Riverpod NotifierProvider 정의
final tripListViewModelProvider = NotifierProvider<TripListViewModel, TripListState>(() {
  return TripListViewModel();
});
