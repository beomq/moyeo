import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class ScheduleHeader extends StatelessWidget {
  const ScheduleHeader({
    super.key,
    required this.isViewer,
    required this.onOpenReorder,
    this.onManageTrip,
    this.onAdd,
    this.compact = false,
    this.onManageParticipation,
  });

  final bool isViewer;
  final bool compact;
  final VoidCallback? onAdd;
  final VoidCallback onOpenReorder;
  final VoidCallback? onManageTrip;
  final VoidCallback? onManageParticipation;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final manage = onManageTrip ?? onManageParticipation;
    final label = onManageTrip != null ? '여행 관리' : '내 참여 날짜';
    final icon = onManageTrip != null ? Icons.tune : Icons.person_outline;
    final key = Key(
      onManageTrip != null
          ? 'schedule-trip-management'
          : 'schedule-personal-dates',
    );
    return Material(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s4,
        ),
        child: Row(
          spacing: AppSpacing.s8,
          children: [
            Expanded(
              child: Text(
                compact ? '일별 일정' : '시간별 타임라인',
                style: AppTextStyles.titleMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (manage != null)
              if (compact)
                IconButton(
                  key: key,
                  tooltip: label,
                  style: IconButton.styleFrom(fixedSize: const Size.square(48)),
                  icon: Icon(icon, size: AppSpacing.s20),
                  onPressed: manage,
                )
              else
                TextButton.icon(
                  key: key,
                  onPressed: manage,
                  icon: Icon(icon, size: 18),
                  label: Text(label),
                ),
            if (!isViewer)
              Semantics(
                button: true,
                child: SizedBox(
                  height: 48,
                  child: PressInk(
                    key: const Key('schedule-reorder'),
                    onTap: onOpenReorder,
                    margin: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
                    decoration: BoxDecoration(
                      color:
                          Theme.of(context).brightness == Brightness.dark
                              ? colors.border
                              : colors.primaryLight,
                      borderRadius: AppDecorations.borderMedium,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s12,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '순서 변경',
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 13,
                          color: colors.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (!isViewer && onAdd != null)
              SizedBox.square(
                dimension: 48,
                child: StrongPressMark(
                  child: FloatingActionButton.small(
                    heroTag: null,
                    tooltip: '일정 등록',
                    backgroundColor: colors.primary,
                    elevation: 0,
                    onPressed: onAdd,
                    child: const Icon(Icons.add, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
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
