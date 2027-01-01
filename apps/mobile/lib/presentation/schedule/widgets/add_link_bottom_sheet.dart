import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class AddLinkBottomSheet extends ConsumerStatefulWidget {
  final ScheduleItem schedule;
  final String tripId;

  const AddLinkBottomSheet({
    super.key,
    required this.schedule,
    required this.tripId,
  });

  static Future<void> show({
    required BuildContext context,
    required ScheduleItem schedule,
    required String tripId,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder:
          (context) => AddLinkBottomSheet(schedule: schedule, tripId: tripId),
    );
  }

  @override
  ConsumerState<AddLinkBottomSheet> createState() => _AddLinkBottomSheetState();
}

class _AddLinkBottomSheetState extends ConsumerState<AddLinkBottomSheet> {
  final _urlController = TextEditingController();
  final _commentController = TextEditingController();
  String _selectedType = 'youtube';

  @override
  void dispose() {
    _urlController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppDecorations.radiusXLarge),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s20,
        AppSpacing.s12,
        AppSpacing.s20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: WorkspaceContent(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.borderDark,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Gaps.h16,
            Text(
              '🔗 관련 공유 링크 추가',
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Gaps.h20,
            TextField(
              controller: _urlController,
              style: AppTextStyles.caption.copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: '링크 URL *',
                labelStyle: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
                filled: true,
                fillColor: isDark ? colors.border : colors.background,
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
              ),
            ),
            Gaps.h14,
            TextField(
              controller: _commentController,
              style: AppTextStyles.caption.copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                labelText: '설명 또는 메모',
                labelStyle: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
                filled: true,
                fillColor: isDark ? colors.border : colors.background,
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: isDark ? colors.borderDark : colors.border,
                    width: AppBorders.widthRegular,
                  ),
                  borderRadius: AppDecorations.borderLarge,
                ),
              ),
            ),
            Gaps.h14,
            CustomDropdownFormField<String>(
              value: _selectedType,
              decoration: InputDecoration(
                labelText: '링크 타입',
                labelStyle: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
                filled: true,
                fillColor: isDark ? colors.border : colors.background,
              ),
              items: const [
                DropdownMenuItem(value: 'youtube', child: Text('유튜브 영상')),
                DropdownMenuItem(value: 'blog', child: Text('블로그 / 리뷰')),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedType = val);
                }
              },
            ),
            Gaps.h24,
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 50),
                backgroundColor: colors.buttonBackground,
                shape: RoundedRectangleBorder(
                  borderRadius: AppDecorations.borderMedium,
                ),
              ),
              onPressed: () async {
                final url = _urlController.text.trim();
                if (url.isEmpty) return;
                Navigator.pop(context);

                final meta = parseScheduleMeta(widget.schedule.description);
                final newLinks = List<Map<String, dynamic>>.from(meta.links);
                newLinks.add({
                  'type': _selectedType,
                  'url': url,
                  'comment': _commentController.text.trim(),
                });

                final newPacked = jsonEncode({
                  ...editableScheduleDescription(widget.schedule.description),
                  'links': newLinks,
                });

                final tripRepo = sl<TripRepository>();
                final result = await tripRepo.updateSchedule(
                  id: widget.schedule.id,
                  description: newPacked,
                );

                result.when(
                  success: (_) async {
                    await ref
                        .read(
                          currentUserTripWorkspaceProvider(
                            widget.tripId,
                          ).notifier,
                        )
                        .loadWorkspace(widget.tripId);
                  },
                  failure: (_) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('링크를 추가하지 못했어요. 잠시 후 다시 시도해 주세요.'),
                        ),
                      );
                    }
                  },
                );
              },
              child: Text(
                '추가 완료',
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
            Gaps.h12,
          ],
        ),
      ),
    );
  }
}
