import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';

class PlaceRatingsViewModel
    extends FamilyAsyncNotifier<List<PlaceRating>, String> {
  late final TripRepository _tripRepository;

  @override
  FutureOr<List<PlaceRating>> build(String arg) async {
    _tripRepository = sl<TripRepository>();
    return _fetchRatings();
  }

  String get placeId => arg;

  Future<List<PlaceRating>> _fetchRatings() async {
    final result = await _tripRepository.getPlaceRatings(placeId);
    return result.when(
      success: (ratings) => ratings,
      failure: (error) => throw error,
    );
  }

  // 평점 등록/수정
  Future<Result<void, Exception>> upsertRating(int rating) async {
    final result = await _tripRepository.upsertPlaceRating(placeId, rating);
    return result.when(
      success: (_) async {
        final ratings = await _fetchRatings();
        state = AsyncValue.data(ratings);
        return const Result.success(null);
      },
      failure: (error) {
        return Result.failure(error);
      },
    );
  }

  // 평점 삭제
  Future<Result<void, Exception>> deleteRating() async {
    final result = await _tripRepository.deletePlaceRating(placeId);
    return result.when(
      success: (_) async {
        final ratings = await _fetchRatings();
        state = AsyncValue.data(ratings);
        return const Result.success(null);
      },
      failure: (error) {
        return Result.failure(error);
      },
    );
  }

  // 강제 새로고침
  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _fetchRatings());
  }
}

final placeRatingsViewModelProvider = AsyncNotifierProvider.family<
  PlaceRatingsViewModel,
  List<PlaceRating>,
  String
>(() => PlaceRatingsViewModel());
