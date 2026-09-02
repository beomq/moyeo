import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/mappers/expense_mapper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';

// Trip Repository Provider
final tripRepositoryProvider = Provider<TripRepository>((ref) {
  return sl<TripRepository>();
});

// 여행 목록 데이터를 비동기 로드하는 FutureProvider (Result 패턴 적용)
final tripListProvider = FutureProvider<Result<List<Trip>, Exception>>((
  ref,
) async {
  final repository = ref.watch(tripRepositoryProvider);
  return repository.listTrips();
});

final _viewerWorkspaceDataProvider =
    FutureProvider.family<Result<TripWorkspace, Exception>, ViewerWorkspaceKey>(
      (ref, key) async {
        final identity = ref.watch(currentWorkspaceViewerProvider);
        if (identity == null || identity.userId != key.userId) {
          return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
        }
        final generation = identity.generation;
        final repository = ref.watch(tripRepositoryProvider);
        final result = await repository.getTripWorkspace(key.tripId);
        final currentIdentity = ref.read(currentWorkspaceViewerProvider);
        if (currentIdentity == null ||
            currentIdentity.userId != key.userId ||
            currentIdentity.generation != generation) {
          return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
        }

        return result.when(
          success:
              (workspace) => Result.success(
                sanitizeTripWorkspaceForViewer(
                  workspace: workspace,
                  viewerId: key.userId,
                ),
              ),
          failure: Result.failure,
        );
      },
    );

/// Public data boundary. Callers choose a trip only; the active viewer is
/// derived centrally and cannot be supplied by a UI consumer.
final currentUserTripWorkspaceDataProvider =
    FutureProvider.family<Result<TripWorkspace, Exception>, String>((
      ref,
      tripId,
    ) async {
      final identity = ref.watch(currentWorkspaceViewerProvider);
      if (identity == null) {
        return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
      }
      final key = ViewerWorkspaceKey(userId: identity.userId, tripId: tripId);
      return ref.watch(_viewerWorkspaceDataProvider(key).future);
    });
