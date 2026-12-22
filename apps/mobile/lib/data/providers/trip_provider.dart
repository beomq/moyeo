import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

// Trip Repository Provider
final tripRepositoryProvider = Provider<TripRepository>((ref) {
  return sl<TripRepository>();
});

// 여행 목록 데이터를 비동기 로드하는 FutureProvider (Result 패턴 적용)
final tripListProvider = FutureProvider<Result<List<Trip>, Exception>>((
  ref,
) async {
  final viewer = ref.watch(currentWorkspaceViewerProvider);
  if (viewer == null) return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
  final repository = ref.watch(tripRepositoryProvider);
  var active = true;
  ref.onDispose(() => active = false);
  final result = await repository.listTrips();
  if (!active || ref.read(currentWorkspaceViewerProvider) != viewer) {
    return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
  }
  return result;
});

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
      final provider = currentUserTripWorkspaceProvider(tripId);
      final current = ref.watch(provider);
      if (current.whenOrNull(initial: () => true) == true) {
        return Result.failure(Exception('여행 접근 권한을 확인해 주세요.'));
      }
      final error = current.whenOrNull(error: (message) => message);
      if (error != null) return Result.failure(Exception(error));
      if (ref.read(workspaceReadStatusProvider(tripId)).failed.isNotEmpty) {
        return Result.failure(Exception('여행 정보를 다시 조회해 주세요.'));
      }
      return ref.watch(provider.notifier).ensureWorkspace();
    });
