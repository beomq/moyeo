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
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';

int associatedPhotoGridCrossAxisCountForWidth(double contentWidth) {
  const minTileWidth = 112.0;
  const spacing = 8.0;
  final rawCount =
      ((contentWidth + spacing) / (minTileWidth + spacing)).floor();
  return rawCount.clamp(3, 6).toInt();
}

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
          success: (_) {},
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
    } catch (e) {
      if (mounted && current()) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('사진 업로드 실패: $e')));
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AppCard(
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
                  child: InkWell(
                    onTap: () => _uploadPhotos(widget.schedule),
                    borderRadius: AppDecorations.borderSmall,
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
          if (widget.associatedPhotos.isEmpty)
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
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final crossAxisCount =
                    associatedPhotoGridCrossAxisCountForWidth(
                      constraints.maxWidth,
                    );
                final thumbSize =
                    (constraints.maxWidth - 8 * (crossAxisCount - 1)) /
                    crossAxisCount;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: widget.associatedPhotos.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemBuilder: (context, idx) {
                    final photo = widget.associatedPhotos[idx];
                    final imageUrl =
                        photo.thumbnailUrl.isNotEmpty
                            ? photo.thumbnailUrl
                            : photo.displayUrl;
                    final fullImageUrl =
                        photo.displayUrl.isNotEmpty
                            ? photo.displayUrl
                            : photo.thumbnailUrl;

                    return GestureDetector(
                      onTap: () {
                        showDialog(
                          context: context,
                          builder:
                              (context) => Dialog(
                                backgroundColor: Colors.transparent,
                                insetPadding: EdgeInsets.all(AppSpacing.s10),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    InteractiveViewer(
                                      child: AppNetworkImage.fullRes(
                                        imageUrl: fullImageUrl,
                                        placeholder: const Center(
                                          child: CircularProgressIndicator(),
                                        ),
                                        errorWidget: const Icon(Icons.error),
                                      ),
                                    ),
                                    Positioned(
                                      top: 8,
                                      right: 8,
                                      child: TouchArea(
                                        padding: const EdgeInsets.all(AppSpacing.s2),
                                        child: TouchTarget(
                                          child: CircleAvatar(
                                            backgroundColor: Colors.black54,
                                            child: IconButton(
                                              icon: const Icon(
                                                Icons.close,
                                                color: Colors.white,
                                              ),
                                              onPressed:
                                                  () => Navigator.pop(context),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                        );
                      },
                      child: ClipRRect(
                        borderRadius: AppDecorations.borderMedium,
                        child: AppNetworkImage(
                          imageUrl: imageUrl,
                          width: thumbSize,
                          height: thumbSize,
                          fit: BoxFit.cover,
                          placeholder: Container(
                            color:
                                isDark
                                    ? AppCard.darkElevatedSurface
                                    : colors.background,
                            child: const Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          ),
                          errorWidget: Container(
                            color: colors.border,
                            child: const Icon(Icons.broken_image),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
        ],
      ),
    );
  }
}
