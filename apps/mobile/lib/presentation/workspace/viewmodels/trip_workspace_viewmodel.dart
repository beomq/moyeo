import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../core/util/local_cache_helper.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

class TripWorkspaceViewModel
    extends FamilyNotifier<TripWorkspaceState, String> {
  late final TripRepository _tripRepository;

  @override
  TripWorkspaceState build(String arg) {
    _tripRepository = sl<TripRepository>();

    // 빌드 직후 비동기로 워크스페이스 로드 시작
    Future.microtask(() => loadWorkspace(tripId));

    return const TripWorkspaceState.initial();
  }

  String get tripId => arg;

  // 워크스페이스 로드 비즈니스 로직 (Stale-While-Revalidate 오프라인 캐시 동기화)
  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) async {
    // 이미 success 상태로 데이터가 화면에 표시되고 있다면, 이전 로컬 캐시로 다시 덮어써서 튕기는 현상 방지
    final hasCurrentSuccess = state.maybeWhen(
      success: (_) => true,
      orElse: () => false,
    );

    // 1. 먼저 로컬 캐시 조회 시도 (Offline-First)
    final cachedWorkspace = await LocalCacheHelper.readWorkspaceCache(
      targetTripId,
    );

    if (!hasCurrentSuccess) {
      if (cachedWorkspace != null) {
        // 캐시가 있으면 로딩 없이 캐시 화면을 즉시 노출
        state = TripWorkspaceState.success(cachedWorkspace);
      } else {
        // 캐시가 없는 경우에만 최초 로딩 노출
        state = const TripWorkspaceState.loading();
      }
    }

    // 2. 백그라운드에서 Supabase 원격 데이터 동기화
    final result = await _tripRepository.getTripWorkspace(
      targetTripId,
      includePhotos: includePhotos,
    );

    return result.when(
      success: (workspace) {
        final hydratedWorkspace = _preservePhotosForPartialLoad(
          workspace: workspace,
          cachedWorkspace: cachedWorkspace,
          includePhotos: includePhotos,
        );

        // 원격 데이터 조회 성공 시 상태 갱신 및 캐시 업데이트
        state = TripWorkspaceState.success(hydratedWorkspace);
        if (includePhotos) {
          LocalCacheHelper.saveWorkspaceCache(targetTripId, hydratedWorkspace);
        }
        return Result.success(hydratedWorkspace);
      },
      failure: (error) {
        // 원격 데이터 조회 실패 시
        if (cachedWorkspace == null) {
          // 캐시조차 없다면 에러 화면 노출
          state = TripWorkspaceState.error(
            error.toString().replaceAll('Exception: ', ''),
          );
        }
        // 캐시가 이미 떠있는 상태라면 에러 화면으로 덮어쓰지 않고, UI에서 경고 토스트를 띄울 수 있도록 실패 결과 리턴
        return Result.failure(error);
      },
    );
  }

  TripWorkspace _preservePhotosForPartialLoad({
    required TripWorkspace workspace,
    required TripWorkspace? cachedWorkspace,
    required bool includePhotos,
  }) {
    if (includePhotos || workspace.photos.isNotEmpty) {
      return workspace;
    }

    final currentPhotos = state.whenOrNull(
      success: (currentWorkspace) => currentWorkspace.photos,
    );
    final preservedPhotos =
        currentPhotos?.isNotEmpty == true
            ? currentPhotos!
            : cachedWorkspace?.photos ?? const <Photo>[];

    if (preservedPhotos.isEmpty) {
      return workspace;
    }

    return workspace.copyWith(photos: preservedPhotos);
  }

  // 멤버 역할(권한) 수정 및 워크스페이스 상태 업데이트
  Future<Result<void, Exception>> updateMemberRole({
    required String userId,
    required String role,
  }) async {
    final result = await _tripRepository.updateMemberRole(
      tripId: tripId,
      userId: userId,
      role: role,
    );
    return result.when(
      success: (_) async {
        await loadWorkspace(tripId);
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 여행 나가기 (멤버 탈퇴)
  Future<Result<void, Exception>> leaveTrip(String userId) async {
    final result = await _tripRepository.leaveTrip(
      tripId: tripId,
      userId: userId,
    );
    return result.when(
      success: (_) async {
        await LocalCacheHelper.deleteWorkspaceCache(tripId);
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 여행 삭제
  Future<Result<void, Exception>> deleteTrip() async {
    final result = await _tripRepository.deleteTrip(tripId);
    return result.when(
      success: (_) async {
        await LocalCacheHelper.deleteWorkspaceCache(tripId);
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 여행 정보 수정 및 워크스페이스 상태 업데이트
  Future<Result<void, Exception>> updateTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String baseCurrency,
    required String country,
    required String city,
    required String? existingCoverPath,
    required File? pickedImageFile,
    required bool isImageDeleted,
  }) async {
    final result = await _tripRepository.updateTrip(
      tripId: tripId,
      title: title,
      startDate: startDate,
      endDate: endDate,
      baseCurrency: baseCurrency,
      country: country,
      city: city,
      existingCoverPath: existingCoverPath,
      pickedImageFile: pickedImageFile,
      isImageDeleted: isImageDeleted,
    );
    return result.when(
      success: (_) async {
        await loadWorkspace(tripId);
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 초대 링크 생성
  Future<Result<String, Exception>> createTripInvite({
    required String role,
  }) async {
    return await _tripRepository.createTripInvite(tripId: tripId, role: role);
  }

  // 총무 지정 및 워크스페이스 업데이트
  Future<Result<void, Exception>> updateTreasurer({
    required String newTreasurerId,
    required String currentDescription,
  }) async {
    final result = await _tripRepository.updateTreasurer(
      tripId: tripId,
      newTreasurerId: newTreasurerId,
      currentDescription: currentDescription,
    );
    return result.when(
      success: (_) async {
        await loadWorkspace(tripId);
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }

  // 위시리스트 장소/일정 추가 및 워크스페이스 업데이트
  Future<Result<void, Exception>> addWishlistPlace({
    required String name,
    required String address,
    required String category,
    required String memo,
    required double lat,
    required double lng,
  }) async {
    final result = await _tripRepository.addWishlistPlace(
      tripId: tripId,
      name: name,
      address: address,
      category: category,
      memo: memo,
      lat: lat,
      lng: lng,
    );
    return result.when(
      success: (_) async {
        await loadWorkspace(tripId);
        return const Result.success(null);
      },
      failure: (e) => Result.failure(e),
    );
  }
}

// Riverpod NotifierProvider.family 정의
/// Lifecycle-bound memo derived from the current workspace state.
final workspaceMemoProvider = Provider.family.autoDispose<WorkspaceMemo?, String>((
  ref,
  tripId,
) {
  return ref
      .watch(tripWorkspaceViewModelProvider(tripId))
      .whenOrNull(success: (workspace) => WorkspaceMemo(workspace));
});

final tripWorkspaceViewModelProvider =
    NotifierProvider.family<TripWorkspaceViewModel, TripWorkspaceState, String>(
      TripWorkspaceViewModel.new,
    );
