import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';

class NewJournalCard extends StatelessWidget {
  final VoidCallback onTap;

  const NewJournalCard({
    super.key,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return AppCard(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s24,
        vertical: AppSpacing.s8,
      ),
      padding: AppSpacing.all16,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E24) : Colors.white,
              borderRadius: AppDecorations.borderMedium,
              border: Border.all(color: colors.border.withValues(alpha: 0.5)),
            ),
            child: Icon(
              Icons.flight_takeoff,
              color: colors.textPrimary,
              size: 20,
            ),
          ),
          Gaps.w14,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '새로운 로컬 저널 작성',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                Gaps.h2,
                Text(
                  '동행자들과 감성 지도를 그리세요',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E24) : colors.textPrimary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.add,
              color: isDark ? colors.textPrimary : Colors.white,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }
}
