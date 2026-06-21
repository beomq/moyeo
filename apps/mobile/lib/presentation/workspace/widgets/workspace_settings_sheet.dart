import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/storage_url.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';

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

  final client = Supabase.instance.client;
  final titleController = TextEditingController(text: workspace.trip.title);
  String baseCurrency = workspace.trip.baseCurrency;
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

  XFile? pickedImageFile;
  String? selectedImageName;
  bool isImageDeleted = false;

  // Helper to get remote cover image URL
  String getCoverImageUrl(String path) {
    if (path.startsWith('/api')) {
      return path;
    }
    return toPublicStorageUrl(path);
  }

  final isDark = Theme.of(context).brightness == Brightness.dark;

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
                fillColor:
                    isDark
                        ? const Color(0xFF1E1E24)
                        : const Color(0xFFF9FAFB),
                labelText: label,
                labelStyle: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                    color: AppColors.primary,
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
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
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color:
                            isDark
                                ? const Color(0xFF2A2A38)
                                : Colors.grey.shade200,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                date.toIso8601String().substring(0, 10),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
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
              backgroundColor:
                  isDark ? const Color(0xFF161619) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 24,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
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
                            color: AppColors.textPrimary,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF1F5F9),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.close,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: titleController,
                      decoration: inputDeco('여행 제목 *'),
                    ),
                    const SizedBox(height: 12),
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
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: Colors.grey.shade200,
                                  ),
                                ),
                                child: Text(
                                  country.isNotEmpty ? country : '없음',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '도시 (수정 불가)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: Colors.grey.shade200,
                                  ),
                                ),
                                child: Text(
                                  city.isNotEmpty ? city : '없음',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        buildDateSelector('시작일', startDate, () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: startDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2030),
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
                        const SizedBox(width: 12),
                        buildDateSelector('종료일', endDate, () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: endDate,
                            firstDate: startDate,
                            lastDate: DateTime(2030),
                          );
                          if (picked != null) {
                            setModalState(() {
                              endDate = picked;
                            });
                          }
                        }),
                      ],
                    ),
                    const SizedBox(height: 12),
                    CustomDropdownFormField<String>(
                      value: baseCurrency,
                      decoration: inputDeco('대표 통화'),
                      items: const [
                        DropdownMenuItem(
                          value: 'KRW',
                          child: Text('KRW (₩)'),
                        ),
                        DropdownMenuItem(
                          value: 'JPY',
                          child: Text('JPY (¥)'),
                        ),
                        DropdownMenuItem(
                          value: 'USD',
                          child: Text('USD (\$)'),
                        ),
                        DropdownMenuItem(
                          value: 'EUR',
                          child: Text('EUR (€)'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setModalState(() {
                            baseCurrency = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '커버 이미지 업로드',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    GestureDetector(
                      onTap: () async {
                        try {
                          final picker = ImagePicker();
                          final img = await picker.pickImage(
                            source: ImageSource.gallery,
                          );
                          if (img != null) {
                            setModalState(() {
                              pickedImageFile = img;
                              selectedImageName = img.name;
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
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.grey.shade300,
                                ),
                              ),
                              child: Text(
                                '파일 선택',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                selectedImageName ??
                                    ((hasCover && !isImageDeleted)
                                        ? '기존 이미지 사용 중'
                                        : '선택한 파일 없음'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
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
                      const SizedBox(height: 12),
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: double.infinity,
                              height: 120,
                              color: Colors.grey.shade100,
                              child:
                                  pickedImageFile != null
                                      ? Image.file(
                                        File(pickedImageFile!.path),
                                        fit: BoxFit.cover,
                                      )
                                      : Image.network(
                                        getCoverImageUrl(
                                          existingCoverPath ?? '',
                                        ),
                                        fit: BoxFit.cover,
                                        errorBuilder:
                                            (_, __, ___) => const Center(
                                              child: Icon(
                                                Icons.broken_image,
                                                color: Colors.grey,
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
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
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
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              side: BorderSide(color: Colors.grey.shade300),
                            ),
                            child: Text(
                              '취소',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              if (titleController.text.trim().isEmpty) return;
                              Navigator.pop(context);

                              try {
                                String? newCoverPath = existingCoverPath;
                                if (isImageDeleted) {
                                  newCoverPath = null;
                                }

                                if (pickedImageFile != null) {
                                  final storagePath =
                                      'trips/${workspace.trip.id}/cover_${DateTime.now().millisecondsSinceEpoch}.jpg';
                                  await client.storage
                                      .from('trip-assets')
                                      .upload(
                                        storagePath,
                                        File(pickedImageFile!.path),
                                      );
                                  newCoverPath = storagePath;
                                }

                                final newDesc = jsonEncode({
                                  'country': country,
                                  'city': city,
                                  'coverImageUrl': newCoverPath,
                                });

                                await client
                                    .from('trips')
                                    .update({
                                      'title': titleController.text.trim(),
                                      'start_date': startDate
                                          .toIso8601String()
                                          .substring(0, 10),
                                      'end_date': endDate
                                          .toIso8601String()
                                          .substring(0, 10),
                                      'base_currency': baseCurrency,
                                      'description': newDesc,
                                    })
                                    .eq('id', workspace.trip.id);

                                await ref
                                    .read(
                                      tripWorkspaceViewModelProvider(
                                        workspace.trip.id,
                                      ).notifier,
                                    )
                                    .loadWorkspace(workspace.trip.id);

                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('여행 정보가 성공적으로 수정되었습니다.'),
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('여행 정보 수정 실패: $e'),
                                    ),
                                  );
                                }
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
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
                    const SizedBox(height: 20),
                    const Divider(color: Color(0xFFE2E8F0), height: 1),
                    const SizedBox(height: 20),
                    Text(
                      '여행을 삭제하면 사진, 일정, 장소, 경비 기록이 모두 함께 삭제됩니다. 삭제 후에는 되돌릴 수 없습니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () async {
                        Navigator.pop(context);
                        await deleteTripWorkspace(context, workspace.trip.id);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFEF2F2),
                        foregroundColor: const Color(0xFFEF4444),
                        side: const BorderSide(color: Color(0xFFFCA5A5)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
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

Future<void> leaveTripWorkspace(BuildContext context, String tripId) async {
  final client = Supabase.instance.client;
  final currentUserId = client.auth.currentUser?.id;
  if (currentUserId == null) return;

  final confirm = await showDialog<bool>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: const Text('여행 나가기 🚪'),
          content: const Text('이 여행에서 나가시겠습니까? 참여 멤버에서 탈퇴처리 됩니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('나가기'),
            ),
          ],
        ),
  );

  if (confirm == true) {
    try {
      await client
          .from('trip_members')
          .delete()
          .eq('trip_id', tripId)
          .eq('user_id', currentUserId);

      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('여행을 탈퇴했습니다.')));
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('여행 나가기 실패: $e')));
      }
    }
  }
}

Future<void> deleteTripWorkspace(BuildContext context, String tripId) async {
  final client = Supabase.instance.client;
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
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('삭제'),
            ),
          ],
        ),
  );

  if (confirm == true) {
    try {
      final photosData = await client
          .from('photos')
          .select('storage_path')
          .eq('trip_id', tripId);
      final List<String> paths =
          (photosData as List)
              .map((p) => p['storage_path'] as String)
              .toList();
      if (paths.isNotEmpty) {
        await client.storage.from('trip-assets').remove(paths);
      }

      await client.from('trips').delete().eq('id', tripId);

      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('여행이 삭제되었습니다.')));
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('여행 삭제 실패: $e')));
      }
    }
  }
}
