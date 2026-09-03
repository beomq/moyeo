import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/presentation/common_widgets/place_photo_image.dart';

void showWorkspaceSettingsDialog(
  BuildContext context,
  WidgetRef ref,
  TripWorkspace workspace,
  bool isOwner,
) {
  if (!isOwner) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('여행 정보는 여행장(Owner)만 수정할 수 있습니다.')),
    );
    return;
  }

  final titleController = TextEditingController(text: workspace.trip.title);
  const supportedCurrencies = ['KRW', 'JPY', 'USD', 'EUR'];
  String baseCurrency =
      supportedCurrencies.contains(workspace.trip.baseCurrency)
          ? workspace.trip.baseCurrency
          : supportedCurrencies.first;
  DateTime startDate =
      DateTime.tryParse(workspace.trip.startDate) ?? DateTime.now();
  DateTime endDate =
      DateTime.tryParse(workspace.trip.endDate) ?? DateTime.now();

  // Parse description JSON
  Map<String, dynamic> descMap = {};
  try {
    if (workspace.trip.description.startsWith('{')) {
      descMap = jsonDecode(workspace.trip.description);
    }
  } catch (_) {}

  String country = descMap['country'] ?? '';
  String city = descMap['city'] ?? '';
  String? existingCoverPath = descMap['coverImageUrl'];

  File? pickedImageFile;
  String? selectedImageName;
  bool isImageDeleted = false;

  // Helper to get remote cover image URL
  String getCoverImageUrl(String path) {
    if (path.startsWith('/api')) {
      return path;
    }
    return toPublicStorageUrl(path);
  }

  final colors = AppColors.of(context);

  showDialog(
    context: context,
    barrierDismissible: true,
    builder:
        (context) => StatefulBuilder(
          builder: (context, setModalState) {
            final hasCover =
                existingCoverPath != null && existingCoverPath.isNotEmpty;

            InputDecoration inputDeco(String label) {
              return InputDecoration(
                filled: true,
                fillColor: colors.surface,
                labelText: label,
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: AppDecorations.borderLarge,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: AppDecorations.borderLarge,
                  borderSide: BorderSide(
                    color: colors.primary,
                    width: AppBorders.widthRegular,
                  ),
                ),
                contentPadding: AppSpacing.all16,
              );
            }

            Widget buildDateSelector(
              String label,
              DateTime date,
              VoidCallback onTap,
            ) {
              return Expanded(
                child: InkWell(
                  onTap: onTap,
                  borderRadius: AppDecorations.borderLarge,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,

                      vertical: AppSpacing.s14,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: AppDecorations.borderLarge,
                      border: Border.all(color: colors.border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                        Gaps.w8,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Gaps.h2,
                              Text(
                                date.toIso8601String().substring(0, 10),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Dialog(
              backgroundColor: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: AppDecorations.borderXLarge,
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s24,
              ),
              child: SingleChildScrollView(
                padding: AppSpacing.all24,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '여행 정보 수정',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            padding: const EdgeInsets.all(AppSpacing.s6),
                            decoration: BoxDecoration(
                              color: colors.catBackground,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.close,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Gaps.h20,
                    TextField(
                      controller: titleController,
                      decoration: inputDeco('여행 제목 *'),
                    ),
                    Gaps.h12,
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '국가 (수정 불가)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Gaps.h6,
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s16,
                                  vertical: AppSpacing.s14,
                                ),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: colors.catBackground,
                                  borderRadius: AppDecorations.borderLarge,
                                  border: Border.all(color: colors.border),
                                ),
                                child: Text(
                                  country.isNotEmpty ? country : '없음',
                                  style: AppTextStyles.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Gaps.w12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '도시 (수정 불가)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Gaps.h6,
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s16,
                                  vertical: AppSpacing.s14,
                                ),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: colors.catBackground,
                                  borderRadius: AppDecorations.borderLarge,
                                  border: Border.all(color: colors.border),
                                ),
                                child: Text(
                                  city.isNotEmpty ? city : '없음',
                                  style: AppTextStyles.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Gaps.h12,
                    Row(
                      children: [
                        buildDateSelector('시작일', startDate, () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: startDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2030),
                            locale: const Locale('ko', 'KR'),
                          );
                          if (picked != null) {
                            setModalState(() {
                              startDate = picked;
                              if (endDate.isBefore(startDate)) {
                                endDate = startDate;
                              }
                            });
                          }
                        }),
                        Gaps.w12,
                        buildDateSelector('종료일', endDate, () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: endDate,
                            firstDate: startDate,
                            lastDate: DateTime(2030),
                            locale: const Locale('ko', 'KR'),
                          );
                          if (picked != null) {
                            setModalState(() {
                              endDate = picked;
                            });
                          }
                        }),
                      ],
                    ),
                    Gaps.h12,
                    CustomDropdownFormField<String>(
                      value: baseCurrency,
                      decoration: inputDeco('대표 통화'),
                      items: const [
                        DropdownMenuItem(value: 'KRW', child: Text('KRW (₩)')),
                        DropdownMenuItem(value: 'JPY', child: Text('JPY (¥)')),
                        DropdownMenuItem(value: 'USD', child: Text('USD (\$)')),
                        DropdownMenuItem(value: 'EUR', child: Text('EUR (€)')),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setModalState(() {
                            baseCurrency = val;
                          });
                        }
                      },
                    ),
                    Gaps.h16,
                    Text(
                      '커버 이미지 업로드',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: colors.textSecondary,
                      ),
                    ),
                    Gaps.h6,
                    GestureDetector(
                      onTap: () async {
                        try {
                          final img =
                              await sl<ImagePickerService>().pickFromGallery();
                          if (img != null) {
                            setModalState(() {
                              pickedImageFile = img;
                              selectedImageName = path.basename(img.path);
                              isImageDeleted = false;
                            });
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('이미지 선택 실패: $e')),
                            );
                          }
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s16,
                          vertical: AppSpacing.s14,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: AppDecorations.borderLarge,
                          border: Border.all(color: colors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.s10,
                                vertical: AppSpacing.s6,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: AppDecorations.borderSmall,
                                border: Border.all(color: colors.border),
                              ),
                              child: Text(
                                '파일 선택',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            Gaps.w12,
                            Expanded(
                              child: Text(
                                selectedImageName ??
                                    ((hasCover && !isImageDeleted)
                                        ? '기존 이미지 사용 중'
                                        : '선택한 파일 없음'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (pickedImageFile != null ||
                        (hasCover && !isImageDeleted)) ...[
                      Gaps.h12,
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: AppDecorations.borderMedium,
                            child: Container(
                              width: double.infinity,
                              height: 120,
                              color: colors.catBackground,
                              child:
                                  pickedImageFile != null
                                      ? Image.file(
                                        pickedImageFile!,
                                        fit: BoxFit.cover,
                                        errorBuilder:
                                            (_, __, ___) => Container(
                                              decoration: BoxDecoration(
                                                color: colors.catBackground,
                                              ),
                                              child: Center(
                                                child: Icon(
                                                  Icons.broken_image,
                                                  color: colors.textSecondary,
                                                ),
                                              ),
                                            ),
                                      )
                                      : LayoutBuilder(
                                        builder:
                                            (context, constraints) =>
                                                (existingCoverPath ?? '')
                                                        .startsWith(
                                                          '/api/places/photo',
                                                        )
                                                    ? PlacePhotoImage(
                                                      coverImage:
                                                          existingCoverPath,
                                                      width:
                                                          constraints.maxWidth,
                                                      height: 120,
                                                      fit: BoxFit.cover,
                                                      fallback: Container(
                                                        decoration: BoxDecoration(
                                                          color:
                                                              colors
                                                                  .catBackground,
                                                        ),
                                                      ),
                                                    )
                                                    : AppNetworkImage(
                                                      imageUrl:
                                                          getCoverImageUrl(
                                                            existingCoverPath ??
                                                                '',
                                                          ),
                                                      width:
                                                          constraints.maxWidth,
                                                      height: 120,
                                                      fit: BoxFit.cover,
                                                      errorWidget: Container(
                                                        decoration: BoxDecoration(
                                                          color:
                                                              colors
                                                                  .catBackground,
                                                        ),
                                                        child: Center(
                                                          child: Icon(
                                                            Icons.broken_image,
                                                            color:
                                                                colors
                                                                    .textSecondary,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                      ),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: GestureDetector(
                              onTap: () {
                                setModalState(() {
                                  pickedImageFile = null;
                                  selectedImageName = null;
                                  if (hasCover) {
                                    isImageDeleted = true;
                                  }
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.all(AppSpacing.s4),
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    Gaps.h24,
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(
                              padding: AppSpacing.v14,

                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              side: BorderSide(color: colors.border),
                            ),
                            child: Text(
                              '취소',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        Gaps.w12,
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              if (titleController.text.trim().isEmpty) return;
                              Navigator.pop(context);

                              final result = await ref
                                  .read(
                                    currentUserTripWorkspaceProvider(
                                      workspace.trip.id,
                                    ).notifier,
                                  )
                                  .updateTrip(
                                    title: titleController.text.trim(),
                                    startDate: startDate
                                        .toIso8601String()
                                        .substring(0, 10),
                                    endDate: endDate
                                        .toIso8601String()
                                        .substring(0, 10),
                                    baseCurrency: baseCurrency,
                                    country: country,
                                    city: city,
                                    existingCoverPath: existingCoverPath,
                                    pickedImageFile: pickedImageFile,
                                    isImageDeleted: isImageDeleted,
                                  );

                              result.when(
                                success: (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('여행 정보가 성공적으로 수정되었습니다.'),
                                      ),
                                    );
                                  }
                                },
                                failure: (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '여행 정보 수정 실패: ${e.toString().replaceAll('Exception: ', '')}',
                                        ),
                                      ),
                                    );
                                  }
                                },
                              );
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: Colors.white,
                              padding: AppSpacing.v14,

                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              elevation: 0,
                            ),
                            child: const Text(
                              '수정 완료',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Gaps.h20,
                    Divider(color: colors.border, height: 1),
                    Gaps.h20,
                    Text(
                      '여행을 삭제하면 사진, 일정, 장소, 경비 기록이 모두 함께 삭제됩니다. 삭제 후에는 되돌릴 수 없습니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    Gaps.h12,
                    ElevatedButton(
                      onPressed: () async {
                        await deleteTripWorkspace(
                          context,
                          ref,
                          workspace.trip.id,
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.dangerLight,
                        foregroundColor: colors.danger,
                        side: BorderSide(color: colors.danger),
                        padding: AppSpacing.v14,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      child: const Text(
                        '여행 삭제하기',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
  );
}

Future<void> leaveTripWorkspace(
  BuildContext context,
  WidgetRef ref,
  String tripId,
) async {
  final currentUserId = ref.read(currentUserProvider)?.id;
  if (currentUserId == null) return;

  final confirm = await showDialog<bool>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: const Text('여행 나가기 🚪'),
          content: const Text('이 여행에서 나가시겠습니까? 참여 멤버에서 탈퇴 처리 됩니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),

              onPressed: () => Navigator.pop(context, true),
              child: const Text('나가기'),
            ),
          ],
        ),
  );

  if (confirm == true) {
    final result = await ref
        .read(currentUserTripWorkspaceProvider(tripId).notifier)
        .leaveTrip(currentUserId);

    result.when(
      success: (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('여행을 탈퇴했습니다.')));
          ref.read(tripListViewModelProvider.notifier).loadTrips();
          context.go('/trips');
        }
      },
      failure: (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '여행 나가기 실패: ${e.toString().replaceAll('Exception: ', '')}',
              ),
            ),
          );
        }
      },
    );
  }
}

Future<void> deleteTripWorkspace(
  BuildContext context,
  WidgetRef ref,
  String tripId,
) async {
  final confirm = await showDialog<bool>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: const Text('여행 삭제'),
          content: const Text(
            '정말로 이 여행을 삭제하시겠습니까?\n해당 여행의 모든 일정, 지출 및 사진 데이터가 함께 영구 삭제되며 복구할 수 없습니다.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('삭제'),
            ),
          ],
        ),
  );

  if (confirm == true) {
    final result =
        await ref
            .read(currentUserTripWorkspaceProvider(tripId).notifier)
            .deleteTrip();

    result.when(
      success: (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('여행이 삭제되었습니다.')));
          ref.read(tripListViewModelProvider.notifier).loadTrips();
          context.go('/trips');
        }
      },
      failure: (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '여행 삭제 실패: ${e.toString().replaceAll('Exception: ', '')}',
              ),
            ),
          );
        }
      },
    );
  }
}
