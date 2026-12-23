import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../data/providers/trip_provider.dart';
import '../../../../core/util/result.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_state.dart';
import 'my_page_stats_viewmodel.dart';

class ProfileViewModel extends Notifier<ProfileState> {
  late TripRepository _tripRepository;
  var _sequence = 0;

  @override
  ProfileState build() {
    ref.watch(currentWorkspaceViewerProvider);
    _tripRepository = ref.watch(tripRepositoryProvider);
    ref.onDispose(() => _sequence++);
    return const ProfileState.initial();
  }

  bool _current(WorkspaceViewerIdentity viewer, int sequence) =>
      sequence == _sequence && ref.read(currentWorkspaceViewerProvider) == viewer;

  // 프로필 로드
  Future<void> loadProfile(String userId) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null || viewer.userId != userId) return;
    final sequence = ++_sequence;
    if (state.whenOrNull(success: (p) => p.id) != userId) {
      state = const ProfileState.loading();
    }
    final result = await _tripRepository.getProfile(userId);
    if (!_current(viewer, sequence)) return;
    state = result.when(
      success: (profile) => profile.id == userId
          ? ProfileState.success(profile)
          : const ProfileState.error('로그인 사용자가 변경되었습니다.'),
      failure:
          (error) => ProfileState.error(
            error.toString().replaceAll('Exception: ', ''),
          ),
    );
  }

  // 프로필 업데이트 (이름 및 아바타 경로)
  Future<Result<UserProfile, Exception>> updateProfile({
    required String userId,
    String? name,
    String? avatarUrl,
    String? baseCurrency,
  }) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null || viewer.userId != userId) {
      return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
    }
    final previous = state;
    final sequence = ++_sequence;
    final result = await _tripRepository.updateProfile(
      userId: userId,
      name: name,
      avatarUrl: avatarUrl,
      baseCurrency: baseCurrency,
    );

    if (!_current(viewer, sequence)) {
      return Result.failure(Exception('프로필 요청이 변경되었습니다.'));
    }
    if (result case Success(:final value)) {
      if (value.id != userId) {
        return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
      }
      state = ProfileState.success(value);
      if (previous.whenOrNull(success: (p) => p.baseCurrency) != value.baseCurrency) {
        ref.invalidate(myPageStatsProvider);
      }
    } else if (previous.whenOrNull(loading: () => true) == true) {
      state = const ProfileState.error('프로필을 다시 불러와 주세요.');
    }
    return result;
  }

  // 아바타 파일 업로드
  Future<Result<String, Exception>> uploadAvatar({
    required String userId,
    required File file,
  }) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null || viewer.userId != userId) {
      return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
    }
    final sequence = _sequence;
    final result = await _tripRepository.uploadAvatar(userId: userId, file: file);
    if (!_current(viewer, sequence)) {
      return Result.failure(Exception('프로필 요청이 변경되었습니다.'));
    }
    return result;
  }
}

final profileViewModelProvider =
    NotifierProvider<ProfileViewModel, ProfileState>(ProfileViewModel.new);
