import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';

extension ExpenseLabelColors on BuildContext {
  // 밝은 바탕에서는 강조색만으로 작은 글자를 읽기 어렵다.
  Color expenseLabel(Color accent) {
    if (Theme.of(this).brightness == Brightness.dark) return accent;
    return Color.alphaBlend(colors.textPrimary.withValues(alpha: 0.45), accent);
  }
}

bool isLocalExpenseExcluded(Expense expense) =>
    expense.isDeposit ||
    expense.visibility == ExpenseVisibility.private ||
    ExpenseUsageX.fromPaymentType(expense.paymentType) != ExpenseUsage.shared;

String expenseSettlementLabel(SettlementExpenseRow row, SettlementRead read) {
  if (!row.isShared) return '정산 제외';
  final questions = read.questions(row);
  if (questions.length == 1 && questions.single == 'ambiguous_status') {
    return '기존 마감 확인 필요';
  }
  if (questions.isNotEmpty) return '정산 확인 필요';
  if (row.batchId == null && row.reasons.isNotEmpty) {
    return read.snapshot.start?.notCounted.contains(row.expense.id) == true
        ? '정산에서 빠짐'
        : '정산 전';
  }
  return switch (row.settlementKind) {
    SettlementKind.open => row.waiting ? '새 지출 대기' : '정산 전',
    SettlementKind.direct => '직접 수납 완료',
    SettlementKind.batch when row.legacyClosed => '기존 마감 유지 · 직접 수납 아님',
    SettlementKind.batch when row.batchId != null =>
      row.expense.settlementStatus == 'settled' ? '묶음 마감' : '묶음 정산',
    SettlementKind.batch => '마감 근거 확인 필요',
    SettlementKind.notRequired => '이체 불필요',
    SettlementKind.review => '정산 확인 필요',
  };
}

class ExpenseBadges extends StatelessWidget {
  const ExpenseBadges({
    super.key,
    required this.expense,
    this.compact = true,
    this.row,
  });

  final Expense expense;
  final bool compact;
  final SettlementExpenseRow? row;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.s6,
      runSpacing: AppSpacing.s4,
      children: [
        ExpenseUsageBadge(expense: expense, compact: compact, row: row),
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
    this.row,
  });

  final Expense expense;
  final bool compact;
  final SettlementExpenseRow? row;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final usage = ExpenseUsageX.fromPaymentType(expense.paymentType);
    final isExcluded =
        row != null ? !row!.isShared : isLocalExpenseExcluded(expense);
    final label =
        expense.isDeposit
            ? '공금 입금 (정산 제외)'
            : isExcluded && usage == ExpenseUsage.shared
            ? '개인 지출 (정산 제외)'
            : usage.label;
    final tint = context.primaryTint;
    final (foreground, background) =
        isExcluded
            ? (context.expenseLabel(colors.warning), colors.warningLight)
            : (tint.text, tint.fill);
    return _ExpenseBadge(
      icon: isExcluded ? Icons.remove_circle_outline : Icons.group_outlined,
      label: label,
      foreground: foreground,
      background: background,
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
      foreground: context.expenseLabel(
        isPrivate ? colors.warning : colors.textSecondary,
      ),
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
