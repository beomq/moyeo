import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class PersonalVisitPrecisionSelector extends StatelessWidget {
  const PersonalVisitPrecisionSelector({
    super.key,
    required this.value,
    required this.keyPrefix,
    required this.enabled,
    required this.onChanged,
  });

  final PersonalVisitDatePrecision value;
  final String keyPrefix;
  final bool enabled;
  final ValueChanged<PersonalVisitDatePrecision> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      container: true,
      label: '기간 단위',
      child: Row(
        children: [
          for (final option in const [
            (PersonalVisitDatePrecision.day, '날짜', 'day'),
            (PersonalVisitDatePrecision.month, '월', 'month'),
            (PersonalVisitDatePrecision.year, '연도', 'year'),
          ]) ...[
            if (option.$1 != PersonalVisitDatePrecision.day) Gaps.w8,
            Expanded(
              child: Semantics(
                key: ValueKey('$keyPrefix-${option.$3}'),
                button: true,
                selected: value == option.$1,
                label: '기간 단위 ${option.$2}',
                child: OutlinedButton(
                  onPressed: enabled ? () => onChanged(option.$1) : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor:
                        value == option.$1
                            ? context.primaryTint.text
                            : colors.textSecondary,
                    backgroundColor:
                        value == option.$1
                            ? context.primaryTint.fill
                            : colors.surface,
                    side: BorderSide(
                      color:
                          value == option.$1 ? colors.primary : colors.border,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s8,
                    ),
                  ).withPressMark(context),
                  child: Text(
                    option.$2,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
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
