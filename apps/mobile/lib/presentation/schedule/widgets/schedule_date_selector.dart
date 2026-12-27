import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class ScheduleDateSelector extends StatelessWidget {
  final List<DateTime> days;
  final String selectedDate;
  final ValueChanged<String> onSelect;
  final bool showUndated;
  final bool showOutside;

  const ScheduleDateSelector({
    super.key,
    required this.days,
    required this.selectedDate,
    required this.onSelect,
    this.showUndated = false,
    this.showOutside = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWishlistSelected = selectedDate == 'wishlist';

    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s20,
        vertical: AppSpacing.s8,
      ),
      padding: const EdgeInsets.all(AppSpacing.s4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderLarge,
        border: Border.all(color: colors.border),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // 1. 위시리스트 (가고 싶은 곳) 칩
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.s4),
              child: GestureDetector(
                onTap: () => onSelect('wishlist'),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 78),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s10,
                    vertical: AppSpacing.s8,
                  ),
                  decoration: BoxDecoration(
                    color:
                        isWishlistSelected
                            ? colors.primary
                            : Colors.transparent,
                    borderRadius: AppDecorations.borderMedium,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.favorite,
                        color:
                            isWishlistSelected
                                ? Colors.white
                                : (isDark ? colors.dangerLight : colors.danger),
                        size: 11,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '가고 싶은 곳',
                        style: AppTextStyles.caption.copyWith(
                          color:
                              isWishlistSelected
                                  ? Colors.white
                                  : colors.textSecondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            for (final (key, label) in [
              if (showUndated) (undatedScheduleDateKey, '날짜 미정'),
              if (showOutside) (outsideScheduleDateKey, '기간 밖'),
            ])
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.s4),
                child: GestureDetector(
                  onTap: () => onSelect(key),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 70),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s10,
                      vertical: AppSpacing.s8,
                    ),
                    decoration: BoxDecoration(
                      color:
                          selectedDate == key
                              ? colors.primary
                              : Colors.transparent,
                      borderRadius: AppDecorations.borderMedium,
                    ),
                    child: Text(
                      label,
                      style: AppTextStyles.caption.copyWith(
                        color:
                            selectedDate == key
                                ? Colors.white
                                : colors.textSecondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            // 2. 날짜 칩들
            ...days.map((day) {
              final key = dateKey(day);
              final selected = key == selectedDate;
              return Padding(
                padding: const EdgeInsets.only(right: AppSpacing.s4),
                child: GestureDetector(
                  onTap: () => onSelect(key),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 54),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s10,
                      vertical: AppSpacing.s8,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? colors.primary : Colors.transparent,
                      borderRadius: AppDecorations.borderMedium,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          weekdayKo(day),
                          style: AppTextStyles.caption.copyWith(
                            color: selected ? Colors.white : colors.textLight,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${day.day}', // 월은 뺌
                          style: AppTextStyles.bodySmall.copyWith(
                            color:
                                selected ? Colors.white : colors.textSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
