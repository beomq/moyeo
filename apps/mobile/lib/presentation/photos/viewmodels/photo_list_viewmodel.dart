import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

class PhotoListViewModel {
  PhotoListViewModel(this.ref, this.tripId);
  final Ref ref;
  final String tripId;

  // 사진 업로드 비즈니스 로직
  Future<Result<Photo, Exception>> uploadPhoto(File file) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null || !ref.read(workspaceReadStatusProvider(tripId))
        .canWrite(WorkspaceSection.photos)) {
      return Result.failure(Exception('사진 목록을 다시 확인해 주세요.'));
    }
    final result = await sl<TripRepository>().uploadPhoto(
      tripId: tripId,
      file: file,
    );

    if (result is Success && viewer == ref.read(currentWorkspaceViewerProvider)) {
      await ref.read(currentUserTripWorkspaceProvider(tripId).notifier)
          .refreshSections({WorkspaceSection.photos}, afterWrite: true);
    }
    return result;
  }
}

final photoListViewModelProvider =
    Provider.family<PhotoListViewModel, String>(PhotoListViewModel.new);
