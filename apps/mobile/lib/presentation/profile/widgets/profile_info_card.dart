import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class ProfileInfoCard extends ConsumerStatefulWidget {
  final UserProfile profile;
  final String activeTripBadge;

  const ProfileInfoCard({
    super.key,
    required this.profile,
    required this.activeTripBadge,
  });

  @override
  ConsumerState<ProfileInfoCard> createState() => _ProfileInfoCardState();
}

class _ProfileInfoCardState extends ConsumerState<ProfileInfoCard> {
  late final TextEditingController _nameController;
  bool _isSaving = false;
  File? _selectedImage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile.name ?? '');
  }

  @override
  void didUpdateWidget(covariant ProfileInfoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.name != widget.profile.name && !_isSaving) {
      _nameController.text = widget.profile.name ?? '';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatarImage(ImageSource source) async {
    try {
      final pickedFile = await sl<ImagePickerService>().pickSingleImage(
        source,
        maxWidth: 500,
        maxHeight: 500,
        imageQuality: 85,
      );

      if (!mounted || pickedFile == null) return;

      setState(() {
        _selectedImage = pickedFile;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('이미지 선택 중 오류 발생: $e')));
      }
    }
  }

  void _showPickerBottomSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppDecorations.radiusLarge),
        ),
      ),
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('앨범에서 선택'),
                onTap: () {
                  Navigator.pop(context);
                  _pickAvatarImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('카메라로 촬영'),
                onTap: () {
                  Navigator.pop(context);
                  _pickAvatarImage(ImageSource.camera);
                },
              ),
              if (_selectedImage != null)
                ListTile(
                  leading: const Icon(Icons.delete, color: AppColors.danger),
                  title: const Text(
                    '선택한 이미지 취소',
                    style: TextStyle(color: AppColors.danger),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() {
                      _selectedImage = null;
                    });
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _saveProfile(String userId, String currentAvatarUrl) async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('닉네임을 입력해 주세요.')));
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      String? avatarUrl;

      if (_selectedImage != null) {
        final uploadResult = await ref
            .read(profileViewModelProvider.notifier)
            .uploadAvatar(userId: userId, file: _selectedImage!);

        if (!mounted) return;
        uploadResult.when(
          success: (path) {
            avatarUrl = path;
          },
          failure: (error) {
            throw Exception('아바타 업로드 실패: $error');
          },
        );
      }

      final updateResult = await ref
          .read(profileViewModelProvider.notifier)
          .updateProfile(userId: userId, name: name, avatarUrl: avatarUrl);

      if (!mounted) return;
      updateResult.when(
        success: (_) {
          setState(() {
            _selectedImage = null;
          });
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('프로필이 저장되었습니다.')));
          }
        },
        failure: (error) {
          throw Exception(error.toString().replaceAll('Exception: ', ''));
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('저장 실패: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final avatarUrl = widget.profile.avatarUrl;
    final displayName =
        widget.profile.name ?? widget.profile.email.split('@').first;

    return Container(
      padding: AppSpacing.all24,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderXLarge,
        border: Border.all(color: colors.border.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Center(
            child: Stack(
              children: [
                _selectedImage != null
                    ? CircleAvatar(
                      radius: 50,
                      backgroundColor: colors.background,
                      backgroundImage: FileImage(_selectedImage!),
                    )
                    : AppAvatar(
                      avatarUrl: avatarUrl,
                      name: displayName,
                      radius: 50,
                      backgroundColor: colors.background,
                      textStyle: AppTextStyles.titleLarge,
                    ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: TouchArea(
                    padding: const EdgeInsets.only(
                      left: AppSpacing.s16,
                      top: AppSpacing.s16,
                    ),
                    child: TouchTarget(
                      child: PressInk(
                        onTap: _showPickerBottomSheet,
                        decoration: const BoxDecoration(
                          color: Colors.black,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(AppSpacing.s6),
                          child: const Icon(
                            Icons.camera_alt,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Gaps.h16,
          Text(displayName, style: AppTextStyles.titleMedium),
          Gaps.h4,
          Text(widget.profile.email, style: AppTextStyles.bodySmall),
          Gaps.h12,
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s10,
                  vertical: AppSpacing.s4,
                ),
                decoration: BoxDecoration(
                  color: colors.catBackground,
                  borderRadius: AppDecorations.borderSmall,
                ),
                child: Text(
                  '멤버',
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              Gaps.w8,
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s10,
                  vertical: AppSpacing.s4,
                ),
                decoration: BoxDecoration(
                  color: colors.warningLight,
                  borderRadius: AppDecorations.borderSmall,
                ),
                child: Text(
                  widget.activeTripBadge,
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.warning,
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 32, color: colors.border),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '표시 이름 수정',
                style: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Gaps.h6,
              TextField(
                controller: _nameController,
                maxLength: 10,
                style: TextStyle(color: colors.textPrimary),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: '이름을 입력해 주세요',
                  filled: true,
                  fillColor: isDark ? colors.border : colors.background,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: AppSpacing.s12,
                  ),
                  suffixIcon: Icon(
                    Icons.people_outline,
                    color: colors.textLight,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: AppDecorations.borderMedium,
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: AppDecorations.borderMedium,
                    borderSide: BorderSide(
                      color: colors.primary,
                      width: AppBorders.widthRegular,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Gaps.h16,
          _isSaving
              ? const LoadingIndicator()
              : SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.buttonBackground,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppDecorations.borderMedium,
                    ),
                  ),
                  onPressed:
                      () => _saveProfile(widget.profile.id, avatarUrl ?? ''),
                  child: const Text(
                    '프로필 변경 내역 저장',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
