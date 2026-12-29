import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class ScheduleViewToggle extends StatelessWidget {
  const ScheduleViewToggle({
    super.key,
    required this.showCityView,
    required this.onChanged,
    this.onOpenReorder,
    this.onManageParticipation,
  });

  final bool showCityView;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onOpenReorder;
  final VoidCallback? onManageParticipation;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final action = onOpenReorder ?? onManageParticipation;
    final reorder = onOpenReorder != null;
    return Material(
      color: colors.surface,
      child: Padding(
        padding: AppSpacing.h16,
        child: Row(
          spacing: AppSpacing.s8,
          children: [
            Expanded(
              child: SegmentedButton<bool>(
                style: SegmentedButton.styleFrom(padding: EdgeInsets.zero),
                key: const Key('schedule-view-toggle'),
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('날짜별', semanticsLabel: '날짜별 보기'),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('도시별', semanticsLabel: '도시별 보기'),
                  ),
                ],
                selected: {showCityView},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => onChanged(selection.single),
              ),
            ),
            if (action != null)
              Semantics(
                button: true,
                child: SizedBox(
                  height: 48,
                  child: PressInk(
                    key: Key(
                      reorder ? 'schedule-reorder' : 'schedule-personal-dates',
                    ),
                    onTap: action,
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
                        reorder ? '순서 변경' : '내 참여 날짜',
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
          ],
        ),
      ),
    );
  }
}
