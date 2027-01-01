import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/common_widgets/image_decode.dart';
import '../../../../core/theme/app_spacing.dart';
import 'package:moyeo/presentation/photos/viewmodels/photo_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/core/theme/press_mark.dart';

int photoGridCrossAxisCountForWidth(double contentWidth) {
  const minTileWidth = 112.0;
  const spacing = AppSpacing.s8;
  final rawCount =
      ((contentWidth + spacing) / (minTileWidth + spacing)).floor();
  return rawCount.clamp(2, 6).toInt();
}

class TripPhotosTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  final VoidCallback? onUploadChanged;

  const TripPhotosTab({super.key, required this.workspace, this.onUploadChanged});

  static bool canAdd(TripWorkspace workspace, String? userId, WorkspaceReadStatus status) {
    final member = workspace.members.where((m) => m.id == userId).firstOrNull;
    return member != null && member.role != 'viewer' && status.canWrite(WorkspaceSection.photos);
  }

  @override
  ConsumerState<TripPhotosTab> createState() => TripPhotosTabState();
}

class TripPhotosTabState extends ConsumerState<TripPhotosTab> {
  bool _openingPicker = false;
  bool get isUploading => _uploadingLocalFile != null;
  File? _uploadingLocalFile; // 업로드 중 즉시 보여줄 로컬 미리보기

  @override
  void initState() {
    super.initState();
    final viewer = ref.read(currentWorkspaceViewerProvider);
    Future.microtask(() {
      if (!mounted || viewer != ref.read(currentWorkspaceViewerProvider)) return;
      ref.read(currentUserTripWorkspaceProvider(widget.workspace.trip.id).notifier)
          .ensurePhotos();
    });
  }

  Future<void> openPicker() async {
    final workspace = widget.workspace;
    if (_openingPicker || isUploading || !TripPhotosTab.canAdd(
      workspace,
      ref.read(currentUserProvider)?.id,
      ref.read(workspaceReadStatusProvider(workspace.trip.id)),
    )) {
      return;
    }
    _openingPicker = true;
    try {
      await _showPickerDialog();
    } finally {
      _openingPicker = false;
    }
  }

  Future<void> _showPickerDialog() async {
    final colors = AppColors.of(context);
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder:
          (dialogContext) => Dialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: AppDecorations.borderXLarge,
            ),
            child: TouchArea(
              padding: AppSpacing.all24,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '사진 추가',
                        style: AppTextStyles.titleMedium.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      TouchTarget(
                        child: PressInk(
                          onTap: () => Navigator.pop(dialogContext),
                          decoration: BoxDecoration(
                            color: colors.catBackground,
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(AppSpacing.s4),
                            child: Icon(
                              Icons.close,
                              size: 16,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Gaps.h20,
                  PressInk(
                    onTap: () {
                      Navigator.pop(dialogContext);
                      _pickAndUploadImage(ImageSource.gallery);
                    },
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: AppDecorations.borderLarge,
                      border: Border.all(color: colors.border),
                    ),
                    canRequestFocus: true,
                    enableFeedback: true,
                    child: Padding(
                      padding: AppSpacing.all16,
                      child: Row(
                        children: [
                          Icon(
                            Icons.photo_library_outlined,
                            color: colors.primary,
                            size: 20,
                          ),
                          Gaps.w12,
                          Text(
                            '앨범에서 선택하기',
                            style: AppTextStyles.bodySmall.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Gaps.h10,
                  PressInk(
                    onTap: () {
                      Navigator.pop(dialogContext);
                      _pickAndUploadImage(ImageSource.camera);
                    },
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: AppDecorations.borderLarge,
                      border: Border.all(color: colors.border),
                    ),
                    canRequestFocus: true,
                    enableFeedback: true,
                    child: Padding(
                      padding: AppSpacing.all16,
                      child: Row(
                        children: [
                          Icon(
                            Icons.camera_alt_outlined,
                            color: colors.primary,
                            size: 20,
                          ),
                          Gaps.w12,
                          Text(
                            '카메라로 촬영하기',
                            style: AppTextStyles.bodySmall.copyWith(
                              fontWeight: FontWeight.bold,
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
    );
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    bool current() => mounted && viewer == ref.read(currentWorkspaceViewerProvider);
    try {
      final pickedFile = await sl<ImagePickerService>().pickSingleImage(
        source,
        imageQuality: 95, // 압축 파이프라인에서 WebP 변환하므로 높은 원본 화질 유지
      );

      if (pickedFile == null || !current()) return;

      setState(() {
        _uploadingLocalFile = File(pickedFile.path);
      });

      widget.onUploadChanged?.call();
      final viewModel = ref.read(
        photoListViewModelProvider(widget.workspace.trip.id),
      );
      final result = await viewModel.uploadPhoto(File(pickedFile.path));
      if (!current()) return;

      result.when(
        success: (_) {
          if (!ref.read(workspaceReadStatusProvider(widget.workspace.trip.id))
              .savedButRefreshFailed) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('사진이 성공적으로 업로드됐어요.')),
            );
          }
        },
        failure: (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('사진을 올리지 못했어요. 잠시 후 다시 시도해 주세요.'),
              ),
            );
          }
        },
      );
    } catch (_) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '사진을 추가하지 못했어요. 카메라와 사진 접근을 허용했는지 확인하고 다시 시도해 주세요.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _uploadingLocalFile = null;
        });
        widget.onUploadChanged?.call();
      }
    }
  }

  String _getUploaderName(String uploaderId) {
    final member = widget.workspace.members.firstWhere(
      (m) => m.id == uploaderId,
      orElse:
          () => const TripMember(
            id: '',
            name: '알 수 없음',
            role: 'member',
            status: 'accepted',
          ),
    );
    return member.name;
  }

  @override
  Widget build(BuildContext context) {
    final tripId = widget.workspace.trip.id;
    final status = ref.watch(workspaceReadStatusProvider(tripId));
    if (status.failed.contains(WorkspaceSection.photos)) {
      return Center(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(status.savedButRefreshFailed
              ? '사진을 저장했지만 목록을 불러오지 못했어요.'
              : '사진을 불러오지 못했어요.'),
          TextButton(
            onPressed: () => ref.read(currentUserTripWorkspaceProvider(tripId).notifier)
                .retryFailedReads(),
            child: Text(status.savedButRefreshFailed ? '사진 다시 불러오기' : '다시 시도'),
          ),
        ],
      ));
    }
    if (!status.photosLoaded) {
      return const Center(child: LoadingIndicator(message: '사진을 불러오는 중...'));
    }
    final photos = widget.workspace.photos;
    final me = ref.watch(currentUserProvider)?.id;
    final isGuest = widget.workspace.members.any(
      (m) => m.id == me && m.role == 'viewer',
    );
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: colors.background,
      child: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s20,
                  vertical: AppSpacing.s12,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '공유된 사진 (${photos.length}장)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),

              // 그리드 바디
              Expanded(
                child: AdaptiveLayoutBuilder(
                  builder: (context, metrics) {
                    final horizontalPadding = metrics.horizontalPadding;
                    final contentWidth =
                        metrics.constrainedContentWidth -
                        (horizontalPadding * 2);
                    final crossAxisCount = photoGridCrossAxisCountForWidth(
                      contentWidth,
                    );
                    final tileExtent =
                        (contentWidth -
                            (AppSpacing.s8 * (crossAxisCount - 1))) /
                        crossAxisCount;

                    return RefreshIndicator(
                      onRefresh:
                          () => ref
                              .read(
                                currentUserTripWorkspaceProvider(
                                  tripId,
                                ).notifier,
                              )
                              .refreshSections({WorkspaceSection.photos}),
                      child:
                          (_uploadingLocalFile == null && photos.isEmpty)
                              ? CustomScrollView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                slivers: [SliverFillRemaining(
                                  hasScrollBody: false,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.photo_library_outlined,
                                      size: 64,
                                      color:
                                          isDark
                                              ? const Color(0xFF2E2E38)
                                              : Colors.grey.shade300,
                                    ),
                                    Gaps.h12,
                                    Text(
                                      isGuest
                                          ? '업로드된 사진이 없어요.\n여행장이나 메이트가 올리면 여기에 보여요.'
                                          : '업로드된 사진이 없어요.\n첫 번째 추억을 공유해 보세요!',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                              )])
                              : GridView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: EdgeInsets.fromLTRB(
                                  horizontalPadding,
                                  AppSpacing.s4,
                                  horizontalPadding,
                                  AppSpacing.s12 + MediaQuery.paddingOf(context).bottom,
                                ),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: crossAxisCount,
                                      crossAxisSpacing: AppSpacing.s8,
                                      mainAxisSpacing: AppSpacing.s8,
                                    ),
                                itemCount:
                                    photos.length +
                                    (_uploadingLocalFile != null ? 1 : 0),
                                itemBuilder: (context, index) {
                                  final hasOptimistic =
                                      _uploadingLocalFile != null;
                                  if (hasOptimistic && index == 0) {
                                    return ClipRRect(
                                      borderRadius: AppDecorations.borderSmall,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          PickedPhoto(_uploadingLocalFile!),
                                          Container(
                                            color: Colors.black.withValues(
                                              alpha: 0.35,
                                            ),
                                            child: const Center(
                                              child: SizedBox(
                                                width: 24,
                                                height: 24,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  final photo =
                                      photos[index - (hasOptimistic ? 1 : 0)];
                                  return RepaintBoundary(
                                    child: PressInk(
                                      over: true,
                                      onTap:
                                          () => _showFullscreenViewer(
                                            context,
                                            photo,
                                          ),
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            AppDecorations.borderSmall,
                                      ),
                                      child: ClipRRect(
                                        borderRadius:
                                            AppDecorations.borderSmall,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            AppNetworkImage(
                                              imageUrl: photo.thumbnailUrl,
                                              width: tileExtent,
                                              height: tileExtent,
                                              fit: BoxFit.cover,
                                              placeholder: Container(
                                                color:
                                                    isDark
                                                        ? const Color(
                                                          0xFF1E1E24,
                                                        )
                                                        : Colors.grey.shade200,
                                                child: const Center(
                                                  child: SizedBox(
                                                    width: 24,
                                                    height: 24,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                              errorWidget: const Icon(
                                                Icons.broken_image_outlined,
                                              ),
                                            ),
                                            // 업로더 텍스트 오버레이
                                            Positioned(
                                              bottom: AppSpacing.s4,
                                              left: AppSpacing.s4,
                                              right: AppSpacing.s4,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: AppSpacing.s4,
                                                      vertical: AppSpacing.s2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.5),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  _getUploaderName(
                                                    photo.uploadedBy,
                                                  ),
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: Colors.white,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                    );
                  },
                ),
              ),
            ],
          ),
          // 업로드 중 프로그레스 베리어
          if (isUploading)
            Container(
              color: Colors.black.withValues(alpha: 0.5),
              child: const Center(
                child: LoadingIndicator(message: '사진을 압축하고 업로드하는 중...'),
              ),
            ),
        ],
      ),
    );
  }

  void _showFullscreenViewer(BuildContext context, Photo photo) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) => Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                iconTheme: const IconThemeData(color: Colors.white),
                leading:
                    ModalRoute.of(context)?.impliesAppBarDismissal ?? false
                        ? BackButton(
                          style: const ButtonStyle().pressedWith(
                            PressMark.onStrong,
                          ),
                        )
                        : null,
                title: Text(
                  '업로더: ${_getUploaderName(photo.uploadedBy)}',
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
                actions: [
                  if (photo.takenAt != null)
                    Center(
                      child: Padding(
                        padding: EdgeInsets.only(right: AppSpacing.s16),
                        child: Text(
                          photo.takenAt!.substring(0, 10),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              body: Center(
                child: InteractiveViewer(
                  child: AppNetworkImage.fullRes(
                    imageUrl: photo.displayUrl,
                    fit: BoxFit.contain,
                    placeholder: const CircularProgressIndicator(),
                    errorWidget: const Icon(
                      Icons.broken_image,
                      size: 64,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
            ),
      ),
    );
  }
}
