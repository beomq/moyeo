import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_photo_grid.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/viewer_feedback.dart';

typedef _Batch = ({List<File> remaining, String progress});

// 상세를 다시 열어도 이미 올린 파일은 제외한다. 기기에 따로 저장하지 않는다.
final _uploads = StateProvider.family<_Batch, (String, String)>((ref, key) {
  ref.watch(currentWorkspaceViewerProvider);
  ref.watch(workspaceReadStatusProvider(key.$1).select(
    (status) => status.unavailable || status.removal != null,
  ));
  return (remaining: const [], progress: '');
});

/// 스크롤에 바로 들어가는 일정 사진 카드.
class PhotoUploadSection extends ConsumerStatefulWidget {
  final String tripId;
  final ScheduleItem schedule;
  final List<Photo> associatedPhotos;
  final bool isViewer;

  const PhotoUploadSection({
    super.key,
    required this.tripId,
    required this.schedule,
    required this.associatedPhotos,
    required this.isViewer,
  });

  @override
  ConsumerState<PhotoUploadSection> createState() => _PhotoUploadSectionState();
}

class _PhotoUploadSectionState extends ConsumerState<PhotoUploadSection> {
  Future<void> _uploadPhotos(ScheduleItem item) async {
    final tripId = widget.tripId;
    final feedback = ViewerFeedback(context);
    final batch = ref.read(_uploads((tripId, item.id)).notifier);
    if (widget.isViewer || item.tripId != tripId || !feedback.current ||
        batch.state.progress.isNotEmpty) {
      return;
    }
    bool current() => feedback.current && batch.mounted;
    bool canSend() => current() && mounted && !widget.isViewer &&
        widget.tripId == tripId && widget.schedule.id == item.id;
    final retry = batch.state.remaining.isNotEmpty;
    var images = batch.state.remaining;
    batch.state = (remaining: images, progress: '사진을 준비하고 있어요.');
    var uploaded = 0;
    try {
      if (images.isEmpty) {
        images = await sl<ImagePickerService>().pickMultiImage(imageQuality: 85);
        if (!canSend() || images.isEmpty) return;
      }
      while (uploaded < images.length && canSend()) {
        batch.state = (
          remaining: const [],
          progress: '${uploaded + 1} / ${images.length} 이미지 변환 및 업로드 중...',
        );
        try {
          final result = await sl<TripRepository>().uploadPhoto(
            tripId: tripId,
            file: images[uploaded],
            scheduleId: item.id,
          );
          if (!result.when(success: (_) => true, failure: (_) => false)) break;
          uploaded++;
        } on Exception {
          break;
        }
      }
      if (!current()) return;
      if (uploaded > 0) {
        await feedback.scope.read(currentUserTripWorkspaceProvider(tripId).notifier)
            .refreshSections({WorkspaceSection.photos}, afterWrite: true);
      }
      if (!current()) return;
      if (uploaded == 0) {
        feedback.show('사진을 올리지 못했어요. 잠시 후 다시 시도해 주세요.');
      } else if (uploaded < images.length) {
        feedback.show('사진 ${images.length}장 가운데 $uploaded장을 올렸어요. 나머지만 다시 올려 주세요.');
      } else if (!feedback.scope.read(workspaceReadStatusProvider(tripId)).savedButRefreshFailed) {
        feedback.show('사진이 성공적으로 업로드됐어요.');
      } else if (!mounted) {
        feedback.show('사진은 올렸지만 목록을 새로 불러오지 못했어요.');
      }
    } on Exception {
      if (current()) {
        feedback.show(uploaded == 0
            ? '사진을 올리지 못했어요. 잠시 후 다시 시도해 주세요.'
            : '사진은 올렸지만 목록을 새로 불러오지 못했어요.');
      }
    } finally {
      if (current()) {
        batch.state = (
          remaining: uploaded > 0 || retry ? images.sublist(uploaded) : const [],
          progress: '',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final card = AppCard.decorationOf(context);
    final photos = widget.associatedPhotos;
    final provider = _uploads((widget.tripId, widget.schedule.id));
    final batch = ref.watch(provider);

    return DecoratedSliver(
      decoration: card,
      sliver: SliverPadding(
        padding: card.padding,
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: TouchArea(
                padding: AppSpacing.all20.copyWith(
                  bottom: photos.isEmpty ? null : 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '일정 사진첩',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (!widget.isViewer && batch.remaining.isEmpty &&
                            batch.progress.isEmpty)
                          TouchTarget(
                            child: PressInk(
                              onTap: () => _uploadPhotos(widget.schedule),
                              decoration: BoxDecoration(
                                borderRadius: AppDecorations.borderSmall,
                              ),
                              canRequestFocus: true,
                              enableFeedback: true,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '+ 추가',
                                  style: AppTextStyles.caption.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: colors.primary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Gaps.h14,
                    if (!widget.isViewer && batch.progress.isEmpty && batch.remaining.isNotEmpty)
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: () => _uploadPhotos(widget.schedule),
                            child: Text('남은 ${batch.remaining.length}장 다시 올리기'),
                          ),
                          TextButton(
                            onPressed: () => ref.invalidate(provider),
                            child: const Text('취소'),
                          ),
                        ],
                      ),
                    if (batch.progress.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(bottom: AppSpacing.s12),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.primary,
                              ),
                            ),
                            Gaps.w10,
                            Expanded(
                              child: Text(
                                batch.progress,
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (photos.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20.0),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.photo_outlined,
                                size: 28,
                                color: colors.textLight,
                              ),
                              Gaps.h8,
                              Text(
                                '이 일정과 연동된 사진이 아직 없어요',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (photos.isNotEmpty)
              SliverPadding(
                padding: AppSpacing.all20.copyWith(top: 0),
                sliver: SchedulePhotoGrid(photos: photos),
              ),
          ],
        ),
      ),
    );
  }
}
