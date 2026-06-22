import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class ScheduleDateSelector extends StatelessWidget {
  final List<DateTime> days;
  final String selectedDate;
  final ValueChanged<String> onSelect;

  const ScheduleDateSelector({
    super.key,
    required this.days,
    required this.selectedDate,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWishlistSelected = selectedDate == 'wishlist';

    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: AppSpacing.s20,
        vertical: AppSpacing.s8,
      ),
      padding: EdgeInsets.all(AppSpacing.s4),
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
              padding: EdgeInsets.only(right: AppSpacing.s4),
              child: GestureDetector(
                onTap: () => onSelect('wishlist'),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 78),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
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
                                : (isDark
                                    ? Colors.red.shade300
                                    : Colors.red.shade400),
                        size: 11,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '가고 싶은 곳',
                        style: TextStyle(
                          color:
                              isWishlistSelected
                                  ? Colors.white
                                  : colors.textSecondary,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // 2. 날짜 칩들
            ...days.map((day) {
              final key = dateKey(day);
              final selected = key == selectedDate;
              return Padding(
                padding: EdgeInsets.only(right: AppSpacing.s4),
                child: GestureDetector(
                  onTap: () => onSelect(key),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 54),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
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
                          style: TextStyle(
                            color: selected ? Colors.white : colors.textLight,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${day.day}', // 월은 뺌
                          style: TextStyle(
                            color:
                                selected ? Colors.white : colors.textSecondary,
                            fontSize: 13,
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
