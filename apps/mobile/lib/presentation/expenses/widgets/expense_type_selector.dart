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

    final colors = context.colors;
    return Semantics(
      key: ValueKey('expense-type-$value'),
      button: true,
      selected: isSelected,
      label: title,
      child: Material(
        color: Colors.transparent,
        borderRadius: AppDecorations.borderLarge,
        child: InkWell(
          onTap: () => onTypeChanged(value),
          borderRadius: AppDecorations.borderLarge,
          child: Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.s12),
            padding: AppSpacing.all16,
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: AppDecorations.borderLarge,
              border: Border.all(
                color: isSelected ? colors.primary : colors.border,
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
                    borderRadius: AppDecorations.borderMedium,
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
                              color: colors.textPrimary,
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
                                color: colors.primaryLight,
                                borderRadius: AppDecorations.borderSmall,
                              ),
                              child: Text(
                                badgeText,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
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
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  isSelected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: isSelected ? colors.primary : colors.border,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTypeCard(
          context,
          value: 'personal',
          title: '함께 정산할 지출',
          subtitle: '내가 먼저 내고, 나중에 동행들과 분담합니다.',
          icon: Icons.account_balance_wallet_outlined,
          iconColor: colors.primary,
          bgColor: colors.primaryLight,
        ),
        _buildTypeCard(
          context,
          value: 'common',
          title: '공금 예산에서 지출',
          subtitle: '홈 화면에 누적된 모임 공금 잔액에서 즉시 차감됩니다.',
          icon: Icons.paid_outlined,
          iconColor: colors.warning,
          bgColor: colors.warningLight,
        ),
        _buildTypeCard(
          context,
          value: 'private',
          title: '개인 지출 (정산 제외)',
          subtitle: '개인 예산으로 기록하며 정산에는 포함되지 않습니다.',
          icon: Icons.remove_circle_outline,
          iconColor: colors.warning,
          bgColor: colors.warningLight,
        ),
      ],
    );
  }
}
