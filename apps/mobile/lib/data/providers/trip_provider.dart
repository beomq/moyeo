import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';

// Trip Repository Provider
final tripRepositoryProvider = Provider<TripRepository>((ref) {
  return sl<TripRepository>();
});

// 여행 목록 데이터를 비동기 로드하는 FutureProvider (Result 패턴 적용)
final tripListProvider = FutureProvider<Result<List<Trip>, Exception>>((ref) async {
  final repository = ref.watch(tripRepositoryProvider);
  return repository.listTrips();
});

// 개별 여행 워크스페이스 데이터를 비동기 로드하는 FutureProvider (Family, Result 패턴 적용)
final tripWorkspaceProvider = FutureProvider.family<Result<TripWorkspace, Exception>, String>((ref, tripId) async {
  final repository = ref.watch(tripRepositoryProvider);
  return repository.getTripWorkspace(tripId);
});
