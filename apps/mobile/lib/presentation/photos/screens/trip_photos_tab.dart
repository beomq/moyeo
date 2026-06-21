import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/presentation/photos/viewmodels/photo_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

class TripPhotosTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripPhotosTab({super.key, required this.workspace});

  @override
  ConsumerState<TripPhotosTab> createState() => _TripPhotosTabState();
}

class _TripPhotosTabState extends ConsumerState<TripPhotosTab> {
  final ImagePicker _picker = ImagePicker();
  bool _isUploading = false;
  File? _uploadingLocalFile; // 업로드 중 즉시 보여줄 로컬 미리보기

  @override
  void initState() {
    super.initState();
    _initPhotos();
  }

  @override
  void didUpdateWidget(covariant TripPhotosTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace.photos != widget.workspace.photos) {
      _initPhotos();
    }
  }

  void _initPhotos() {
    Future.microtask(() {
      ref
          .read(photoListViewModelProvider(widget.workspace.trip.id).notifier)
          .initialize(widget.workspace.photos);
    });
  }

  // 사진 촬영 또는 갤러리 선택 다일로그 모달
  void _showPickerDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      useRootNavigator: true,
      builder:
          (dialogContext) => Dialog(
            backgroundColor: isDark ? const Color(0xFF161619) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '사진 추가',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.pop(dialogContext),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : const Color(0xFFF1F5F9),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  InkWell(
                    onTap: () {
                      Navigator.pop(dialogContext);
                      _pickAndUploadImage(ImageSource.gallery);
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 16,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isDark
                                ? const Color(0xFF1D1D21)
                                : const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              isDark
                                  ? const Color(0xFF2E2E38)
                                  : Colors.grey.shade100,
                        ),
                      ),
                      child: Row(
                        children: const [
                          Icon(
                            Icons.photo_library_outlined,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          SizedBox(width: 12),
                          Text(
                            '앨범에서 선택하기',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () {
                      Navigator.pop(dialogContext);
                      _pickAndUploadImage(ImageSource.camera);
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 16,
                      ),
                      decoration: BoxDecoration(
                        color:
                            isDark
                                ? const Color(0xFF1D1D21)
                                : const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              isDark
                                  ? const Color(0xFF2E2E38)
                                  : Colors.grey.shade100,
                        ),
                      ),
                      child: Row(
                        children: const [
                          Icon(
                            Icons.camera_alt_outlined,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          SizedBox(width: 12),
                          Text(
                            '카메라로 촬영하기',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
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
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        imageQuality: 95, // 압축 파이프라인에서 WebP 변환하므로 높은 원본 화질 유지
      );

      if (pickedFile == null) return;

      setState(() {
        _isUploading = true;
        _uploadingLocalFile = File(pickedFile.path);
      });

      final viewModel = ref.read(
        photoListViewModelProvider(widget.workspace.trip.id).notifier,
      );
      final result = await viewModel.uploadPhoto(File(pickedFile.path));

      result.when(
        success: (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('사진이 성공적으로 업로드되었습니다.')),
            );
          }
        },
        failure: (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '사진 업로드 실패: ${error.toString().replaceAll('Exception: ', '')}',
                ),
              ),
            );
          }
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('오류 발생: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadingLocalFile = null;
        });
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
    final photos = ref.watch(photoListViewModelProvider(tripId));
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    final currentUserMember = widget.workspace.members.firstWhere(
      (m) => m.id == currentUserId,
      orElse:
          () => const TripMember(
            id: '',
            name: '',
            role: 'viewer',
            status: 'accepted',
          ),
    );
    final isViewer = currentUserMember.role == 'viewer';

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          Column(
            children: [
              // 상단 제어 바 (공유된 사진 정보만 표기, 추가는 FAB로 이전)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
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
                child: RefreshIndicator(
                  onRefresh:
                      () => ref
                          .read(tripWorkspaceViewModelProvider(tripId).notifier)
                          .loadWorkspace(tripId, includePhotos: true),
                  child:
                      (_uploadingLocalFile == null && photos.isEmpty)
                          ? Center(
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
                                const SizedBox(height: 12),
                                Text(
                                  '업로드된 사진이 없습니다.\n첫 번째 추억을 공유해 보세요!',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          )
                          : GridView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                ),
                            itemCount:
                                photos.length +
                                (_uploadingLocalFile != null ? 1 : 0),
                            itemBuilder: (context, index) {
                              final hasOptimistic = _uploadingLocalFile != null;
                              if (hasOptimistic && index == 0) {
                                return ClipRRect(
                                  borderRadius: AppDecorations.borderSmall,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.file(
                                        _uploadingLocalFile!,
                                        fit: BoxFit.cover,
                                      ),
                                      Container(
                                        color: Colors.black.withValues(
                                          alpha: 0.35,
                                        ),
                                        child: const Center(
                                          child: SizedBox(
                                            width: 24,
                                            height: 24,
                                            child: CircularProgressIndicator(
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
                              return GestureDetector(
                                onTap:
                                    () => _showFullscreenViewer(context, photo),
                                child: ClipRRect(
                                  borderRadius: AppDecorations.borderSmall,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      CachedNetworkImage(
                                        imageUrl: photo.thumbnailUrl,
                                        fit: BoxFit.cover,
                                        placeholder:
                                            (context, url) => Container(
                                              color:
                                                  isDark
                                                      ? const Color(0xFF1E1E24)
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
                                        errorWidget:
                                            (context, url, error) => const Icon(
                                              Icons.broken_image_outlined,
                                            ),
                                      ),
                                      // 업로더 텍스트 오버레이
                                      Positioned(
                                        bottom: 4,
                                        left: 4,
                                        right: 4,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: 0.5,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Text(
                                            _getUploaderName(photo.uploadedBy),
                                            style: const TextStyle(
                                              fontSize: 9,
                                              color: Colors.white,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                ),
              ),
            ],
          ),
          // 업로드 중 프로그레스 베리어
          if (_isUploading)
            Container(
              color: Colors.black.withValues(alpha: 0.5),
              child: const Center(
                child: LoadingIndicator(message: '사진을 압축하고 업로드하는 중...'),
              ),
            ),
        ],
      ),
      floatingActionButton:
          (!isViewer && !_isUploading)
              ? FloatingActionButton(
                onPressed: _showPickerDialog,
                backgroundColor: colors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.add_a_photo),
              )
              : null,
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
                title: Text(
                  '업로더: ${_getUploaderName(photo.uploadedBy)}',
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
                actions: [
                  if (photo.takenAt != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 16.0),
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
                  child: CachedNetworkImage(
                    imageUrl: photo.displayUrl,
                    fit: BoxFit.contain,
                    placeholder:
                        (context, url) => const CircularProgressIndicator(),
                    errorWidget:
                        (context, url, error) => const Icon(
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
