import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

class ScheduleHeader extends StatelessWidget {
  const ScheduleHeader({
    super.key,
    required this.isViewer,
    required this.onOpenReorder,
    this.onManageTrip,
    this.onManageParticipation,
  });

  final bool isViewer;
  final VoidCallback onOpenReorder;
  final VoidCallback? onManageTrip;
  final VoidCallback? onManageParticipation;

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
          if (onManageTrip != null) ...[
            TextButton.icon(
              key: const Key('schedule-trip-management'),
              onPressed: onManageTrip,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('여행 관리'),
            ),
            Gaps.w4,
          ] else if (onManageParticipation != null) ...[
            TextButton.icon(
              key: const Key('schedule-personal-dates'),
              onPressed: onManageParticipation,
              icon: const Icon(Icons.person_outline, size: 18),
              label: const Text('내 참여 날짜'),
            ),
            Gaps.w4,
          ],
          if (!isViewer)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenReorder,
              child: Container(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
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
      ),
    );
  }
}

class ScheduleViewToggle extends StatelessWidget {
  const ScheduleViewToggle({
    super.key,
    required this.showCityView,
    required this.onChanged,
  });

  final bool showCityView;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          0,
          AppSpacing.s16,
          AppSpacing.s8,
        ),
        child: SegmentedButton<bool>(
          key: const Key('schedule-view-toggle'),
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('날짜별 보기'),
              icon: Icon(Icons.calendar_view_day_outlined),
            ),
            ButtonSegment(
              value: true,
              label: Text('도시별 보기'),
              icon: Icon(Icons.location_city_outlined),
            ),
          ],
          selected: {showCityView},
          showSelectedIcon: false,
          onSelectionChanged: (selection) => onChanged(selection.single),
        ),
      ),
    );
  }
}
