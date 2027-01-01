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
  bool _uploadingPhoto = false;
  String _photoUploadProgress = '';

  Future<void> _uploadPhotos(ScheduleItem item) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    bool current() => mounted && viewer != null &&
        viewer == ref.read(currentWorkspaceViewerProvider) && item.tripId == widget.tripId;
    final images = await sl<ImagePickerService>().pickMultiImage(
      imageQuality: 85,
    );
    if (!current() || images.isEmpty) return;

    setState(() {
      _uploadingPhoto = true;
      _photoUploadProgress = '0 / ${images.length} 업로드 준비 중...';
    });

    var uploaded = 0;
    try {
      for (int i = 0; i < images.length; i++) {
        final file = images[i];

        setState(() {
          _photoUploadProgress =
              '${i + 1} / ${images.length} 이미지 변환 및 업로드 중...';
        });

        final result = await sl<TripRepository>().uploadPhoto(
          tripId: widget.tripId,
          file: file,
          scheduleId: item.id,
        );
        if (!current()) return;

        result.when(
          success: (_) => uploaded++,
          failure: (error) {
            throw error;
          },
        );
      }

      await ref
          .read(currentUserTripWorkspaceProvider(widget.tripId).notifier)
          .refreshSections({WorkspaceSection.photos}, afterWrite: true);

      if (mounted && current() && !ref.read(workspaceReadStatusProvider(widget.tripId))
          .savedButRefreshFailed) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('사진이 성공적으로 업로드되었습니다.')));
      }
    } catch (_) {
      if (mounted && current()) {
        final total = images.length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uploaded == 0
                  ? '사진을 올리지 못했어요. 잠시 후 다시 시도해 주세요.'
                  : uploaded < total
                  ? '사진 $total장 가운데 $uploaded장을 올렸어요. 나머지만 다시 올려 주세요.'
                  : '사진은 올렸지만 목록을 새로 불러오지 못했어요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _uploadingPhoto = false;
          _photoUploadProgress = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final card = AppCard.decorationOf(context);
    final photos = widget.associatedPhotos;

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
                        if (!widget.isViewer)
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
                    if (_uploadingPhoto && _photoUploadProgress.isNotEmpty)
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
                            Text(
                              _photoUploadProgress,
                              style: AppTextStyles.caption.copyWith(
                                color: colors.textSecondary,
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
                                '이 일정과 연동된 사진이 아직 없습니다',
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
