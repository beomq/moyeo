import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';

class ExpenseBadges extends StatelessWidget {
  const ExpenseBadges({super.key, required this.expense, this.compact = true});

  final Expense expense;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.s6,
      runSpacing: AppSpacing.s4,
      children: [
        ExpenseUsageBadge(expense: expense, compact: compact),
        ExpenseVisibilityBadge(expense: expense, compact: compact),
      ],
    );
  }
}

class ExpenseUsageBadge extends StatelessWidget {
  const ExpenseUsageBadge({
    super.key,
    required this.expense,
    this.compact = true,
  });

  final Expense expense;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final usage = ExpenseUsageX.fromPaymentType(expense.paymentType);
    final isExcluded = usage != ExpenseUsage.shared;
    return _ExpenseBadge(
      icon: isExcluded ? Icons.remove_circle_outline : Icons.group_outlined,
      label: usage.label,
      foreground: isExcluded ? colors.warning : colors.primary,
      background: isExcluded ? colors.warningLight : colors.primaryLight,
      compact: compact,
    );
  }
}

class ExpenseVisibilityBadge extends StatelessWidget {
  const ExpenseVisibilityBadge({
    super.key,
    required this.expense,
    this.compact = true,
  });

  final Expense expense;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isPrivate = expense.visibility == ExpenseVisibility.private;
    return _ExpenseBadge(
      icon: isPrivate ? Icons.lock_outline : Icons.group_outlined,
      label: isPrivate ? '나만 보기' : '여행 멤버와 공유',
      foreground: isPrivate ? colors.warning : colors.textSecondary,
      background: isPrivate ? colors.warningLight : colors.catBackground,
      compact: compact,
    );
  }
}

class _ExpenseBadge extends StatelessWidget {
  const _ExpenseBadge({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
    required this.compact,
  });

  final IconData icon;
  final String label;
  final Color foreground;
  final Color background;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final vertical = compact ? AppSpacing.s2 : AppSpacing.s4;
    return Semantics(
      label: label,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.s6,
          vertical: vertical,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: AppDecorations.borderSmall,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 13 : 16, color: foreground),
            Gaps.w4,
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: foreground,
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
