import 'package:freezed_annotation/freezed_annotation.dart';
import '../../../../data/models/trip_models.dart';

part 'trip_list_state.freezed.dart';

@freezed
sealed class TripListState with _$TripListState {
  const factory TripListState.initial() = _Initial;
  const factory TripListState.loading() = _Loading;
  const factory TripListState.success(
    List<Trip> trips,
    Trip mainTrip,
    List<Trip> upcomingList,
    List<Trip> pastList,
    List<String> precacheImageUrls, {
    // 대표 여행 외에 오늘 진행 중인 여행들. 시작일·ID 순.
    @Default(<Trip>[]) List<Trip> ongoingList,
    @Default(false) bool fromCache,
  }) = _Success;
  const factory TripListState.error(String message) = _Error;
}
