import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';

class ScheduleHeader extends StatelessWidget {
  final bool isViewer;
  final VoidCallback onOpenReorder;
  final VoidCallback? onOpenGlobal;

  const ScheduleHeader({
    super.key,
    required this.isViewer,
    required this.onOpenReorder,
    this.onOpenGlobal,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        AppSpacing.s14,
        AppSpacing.s20,
        AppSpacing.s10,
      ),
      color: colors.surface,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '시간별 타임라인',
              style: AppTextStyles.titleMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
          if (onOpenGlobal != null) ...[
            TextButton.icon(
              onPressed: onOpenGlobal,
              icon: const Icon(Icons.public, size: 18),
              label: const Text('전체 여정'),
            ),
            Gaps.w4,
          ],
          if (!isViewer) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenReorder,
              child: Container(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12,
                  vertical: AppSpacing.s8,
                ),
                decoration: BoxDecoration(
                  color: isDark ? colors.border : colors.primaryLight,
                  borderRadius: AppDecorations.borderMedium,
                ),
                alignment: Alignment.center,
                child: Text(
                  '순서 변경',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
