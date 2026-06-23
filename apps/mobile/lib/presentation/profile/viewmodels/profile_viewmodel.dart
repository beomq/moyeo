import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_state.dart';

class ProfileViewModel extends Notifier<ProfileState> {
  late final TripRepository _tripRepository;

  @override
  ProfileState build() {
    _tripRepository = sl<TripRepository>();
    return const ProfileState.initial();
  }

  // 프로필 로드
  Future<void> loadProfile(String userId) async {
    state = const ProfileState.loading();
    final result = await _tripRepository.getProfile(userId);
    state = result.when(
      success: (profile) => ProfileState.success(profile),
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
    final result = await _tripRepository.updateProfile(
      userId: userId,
      name: name,
      avatarUrl: avatarUrl,
      baseCurrency: baseCurrency,
    );

    result.when(
      success: (profile) {
        state = ProfileState.success(profile);
      },
      failure: (_) {},
    );

    return result;
  }

  // 아바타 파일 업로드
  Future<Result<String, Exception>> uploadAvatar({
    required String userId,
    required File file,
  }) async {
    return await _tripRepository.uploadAvatar(userId: userId, file: file);
  }
}

final profileViewModelProvider =
    NotifierProvider<ProfileViewModel, ProfileState>(ProfileViewModel.new);
