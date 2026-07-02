import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';

class ExpenseTypeSelector extends StatelessWidget {
  final String selectedType;
  final ValueChanged<String> onTypeChanged;

  const ExpenseTypeSelector({
    super.key,
    required this.selectedType,
    required this.onTypeChanged,
  });

  Widget _buildTypeCard(
    BuildContext context, {
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    String? badgeText,
  }) {
    final isSelected = selectedType == value;

    return GestureDetector(
      onTap: () => onTypeChanged(value),
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.s12),
        padding: AppSpacing.all16,
        decoration: BoxDecoration(
          color: AppColors.of(context).surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color:
                isSelected
                    ? AppColors.of(context).primary
                    : Colors.grey.shade200,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: iconColor, size: 24),
            ),
            Gaps.w14,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.bold,
                          color: AppColors.of(context).textPrimary,
                        ),
                      ),
                      if (badgeText != null) ...[
                        Gaps.w8,
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s6,
                            vertical: AppSpacing.s2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.of(
                              context,
                            ).primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: AppColors.of(context).primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Gaps.h4,
                  Text(
                    subtitle,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.of(context).textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Icon(Icons.check_circle, color: AppColors.of(context).primary)
            else
              Icon(Icons.radio_button_unchecked, color: Colors.grey.shade300),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTypeCard(
          context,
          value: 'personal',
          title: '함께 정산할 지출',
          subtitle: '내가 먼저 내고, 나중에 동행들과 분담합니다.',
          icon: Icons.account_balance_wallet_outlined,
          iconColor: AppColors.of(context).primary,
          bgColor: AppColors.of(context).primary.withValues(alpha: 0.1),
        ),
        _buildTypeCard(
          context,
          value: 'common',
          title: '공금 예산에서 지출',
          subtitle: '홈 화면에 누적된 모임 공금 잔액에서 즉시 차감됩니다.',
          icon: Icons.paid_outlined,
          iconColor: Colors.orange,
          bgColor: Colors.orange.withValues(alpha: 0.1),
        ),
        _buildTypeCard(
          context,
          value: 'private',
          title: '개인 전용 지출',
          subtitle: '개인 물품 구입용. 남들에게 안 보이며 정산에서도 100% 빠집니다.',
          icon: Icons.lock_outline,
          iconColor: Colors.amber.shade700,
          bgColor: Colors.amber.withValues(alpha: 0.1),
          badgeText: '나만 보기',
        ),
      ],
    );
  }
}
