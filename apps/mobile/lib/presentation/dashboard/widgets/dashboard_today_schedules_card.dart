import 'package:flutter/material.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/place_clock.dart';
import '../../../../data/models/trip_models.dart';
import '../viewmodels/today_schedule_projection.dart';
import 'today_schedule_rows.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';

class DashboardTodaySchedulesCard extends StatelessWidget {
  final TripWorkspace workspace;
  final DateTime now;
  final PlaceClock clock;
  final VoidCallback? onViewAllSchedules;

  /// 일정을 넣을 수 있는 사람인지.
  final bool canAdd;

  const DashboardTodaySchedulesCard({
    super.key,
    required this.workspace,
    required this.now,
    required this.clock,
    this.onViewAllSchedules,
    required this.canAdd,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    final todaySchedules = projectTodaySchedules(
      workspace,
      now: now,
      clock: clock,
    );

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: TouchArea(
        padding: AppSpacing.all20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 16,
                        color: colors.textPrimary,
                      ),
                      Gaps.w6,
                      Expanded(
                        child: Text(
                          '오늘의 일정 리스트',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Gaps.w8,
                TouchTarget(
                  child: PressInk(
                    onTap: onViewAllSchedules,
                    decoration: BoxDecoration(
                      borderRadius: AppDecorations.borderSmall,
                    ),
                    child: Row(
                      children: [
                        Text(
                          '전체보기',
                          style: AppTextStyles.caption.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colors.primary,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 14,
                          color: colors.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Gaps.h16,
            if (todaySchedules.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24),
                decoration: BoxDecoration(
                  color:
                      isDark
                          ? const Color(0xFF1E1E24)
                          : const Color(0xFFF9FAFB),
                  borderRadius: AppDecorations.borderLarge,
                  border: Border.all(
                    color:
                        isDark
                            ? const Color(0xFF2A2A38)
                            : const Color(0xFFF3F4F6),
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 32,
                      color: Colors.grey.shade400,
                    ),
                    Gaps.h8,
                    Text(
                      '오늘 등록된 일정이 없어요.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.textSecondary,
                      ),
                    ),
                    Gaps.h4,
                    Text(
                      canAdd
                          ? '일정 탭에서 새로운 경로를 추가해 보세요!'
                          : '여행장이나 메이트가 넣으면 여기에 보여요.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            else
              TodayScheduleRows(
                workspace: workspace,
                entries: todaySchedules.take(5),
                dayLabel: (day) => 'DAY $day',
              ),
          ],
        ),
      ),
    );
  }
}
