import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';

class PhotoListViewModel extends FamilyNotifier<List<Photo>, String> {
  late final TripRepository _tripRepository;

  @override
  List<Photo> build(String arg) {
    _tripRepository = sl<TripRepository>();
    return [];
  }

  String get tripId => arg;

  void initialize(List<Photo> photos) {
    state = photos;
  }

  // 사진 업로드 비즈니스 로직
  Future<Result<Photo, Exception>> uploadPhoto(File file) async {
    final result = await _tripRepository.uploadPhoto(
      tripId: tripId,
      file: file,
    );

    result.when(
      success: (photo) {
        state = [photo, ...state]; // 최신 사진이 위로 오게 정렬
        _updateWorkspace();
      },
      failure: (_) {},
    );
    return result;
  }

  void _updateWorkspace() {
    final workspaceState = ref.read(tripWorkspaceViewModelProvider(tripId));
    workspaceState.whenOrNull(
      success: (workspace) {
        ref.read(tripWorkspaceViewModelProvider(tripId).notifier).state =
            TripWorkspaceState.success(workspace.copyWith(photos: state));
      },
    );
  }
}

final photoListViewModelProvider =
    NotifierProvider.family<PhotoListViewModel, List<Photo>, String>(
      PhotoListViewModel.new,
    );
