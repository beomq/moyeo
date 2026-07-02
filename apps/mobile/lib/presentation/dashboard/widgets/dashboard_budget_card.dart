import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';

class DashboardBudgetCard extends ConsumerWidget {
  final TripWorkspace workspace;

  const DashboardBudgetCard({super.key, required this.workspace});

  String _currencySymbol(String currency) {
    return currency == "JPY"
        ? "¥"
        : currency == "USD"
        ? "\$"
        : "₩";
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserId = ref.read(currentUserProvider)?.id;
    final memberAccess = resolveTripMemberAccess(workspace, currentUserId);
    final isOwner = memberAccess.isOwner;
    final isViewer = memberAccess.isViewer;

    if (isViewer) {
      return const SizedBox.shrink();
    }

    final expenses = workspace.expenses;
    final baseCurrency = workspace.trip.baseCurrency;
    final colors = AppColors.of(context);

    final totalBudget = expenses
        .where((e) {
          if (!e.isDeposit) return false;
          if (e.note.startsWith('{') && e.note.endsWith('}')) {
            try {
              final parsed = jsonDecode(e.note);
              if (parsed['isRequest'] == true) {
                return parsed['requestStatus'] == 'completed';
              }
            } catch (_) {}
          }
          return true;
        })
        .fold<double>(0.0, (sum, e) => sum + e.amountBase);

    final totalSpent = expenses
        .where((e) => !e.isDeposit && e.payerType == 'shared')
        .fold<double>(0.0, (sum, e) => sum + e.amountBase);

    final double percent =
        totalBudget > 0 ? (totalSpent / totalBudget).clamp(0.0, 1.0) : 0.0;
    final int usagePercentage = (percent * 100).round();

    final isUnpaid = totalBudget == 0;

    return Container(
      padding: AppSpacing.all20,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.s8,
                  runSpacing: AppSpacing.s6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 18,
                      color: colors.textPrimary,
                    ),
                    Text(
                      '공금 예산 현황',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (isOwner)
                      GestureDetector(
                        onTap:
                            () => showTreasurerSelectDialog(
                              context,
                              workspace,
                              ref,
                            ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primary.withAlpha(20),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '총무 설정',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.bold,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Gaps.w8,
              Container(
                padding: AppSpacing.chip,
                decoration: BoxDecoration(
                  color:
                      isUnpaid
                          ? (Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF7F1D1D)
                              : const Color(0xFFFEE2E2))
                          : (Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFEFF6FF)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isUnpaid ? '회비 미입금' : '$usagePercentage% 사용됨',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color:
                        isUnpaid
                            ? (Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFEF4444))
                            : colors.primary,
                  ),
                ),
              ),
            ],
          ),
          Gaps.h16,
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 8,
              backgroundColor: colors.catBackground,
              valueColor: AlwaysStoppedAnimation<Color>(
                usagePercentage > 85
                    ? (Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFEF4444))
                    : colors.primary,
              ),
            ),
          ),
          Gaps.h14,
          RichText(
            text: TextSpan(
              style: AppTextStyles.bodySmall.copyWith(color: colors.textLight),
              children: [
                TextSpan(
                  text:
                      '${_currencySymbol(baseCurrency)} ${totalSpent.toStringAsFixed(0)} ',
                  style: AppTextStyles.titleMedium.copyWith(
                    fontSize: 20,
                    color: colors.textPrimary,
                  ),
                ),
                TextSpan(
                  text:
                      '/ 걷은 공금: ${_currencySymbol(baseCurrency)} ${totalBudget.toStringAsFixed(0)}',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w500,
                    color: colors.textLight,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
