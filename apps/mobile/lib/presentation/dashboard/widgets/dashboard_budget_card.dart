import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
      padding: const EdgeInsets.all(20.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFE5E7EB),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 18,
                    color: AppColors.of(context).textPrimary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '공금 예산 현황',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.of(context).textPrimary,
                    ),
                  ),
                  if (isOwner) ...[
                    const SizedBox(width: 8),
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
                          color: AppColors.of(context).primary.withAlpha(20),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '총무 설정',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppColors.of(context).primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color:
                      isUnpaid
                          ? (isDark
                              ? const Color(0xFF7F1D1D)
                              : const Color(0xFFFEE2E2))
                          : (isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFEFF6FF)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isUnpaid ? '회비 미입금' : '$usagePercentage% 사용됨',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color:
                        isUnpaid
                            ? (isDark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFEF4444))
                            : AppColors.of(context).primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 8,
              backgroundColor:
                  isDark ? const Color(0xFF1E1E24) : const Color(0xFFF3F4F6),
              valueColor: AlwaysStoppedAnimation<Color>(
                usagePercentage > 85
                    ? (isDark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFEF4444))
                    : AppColors.of(context).primary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          RichText(
            text: TextSpan(
              style: TextStyle(
                color:
                    isDark ? const Color(0xFF6B6B80) : const Color(0xFF9CA3AF),
                fontSize: 13,
              ),
              children: [
                TextSpan(
                  text:
                      '${_currencySymbol(baseCurrency)} ${totalSpent.toStringAsFixed(0)} ',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.of(context).textPrimary,
                  ),
                ),
                TextSpan(
                  text:
                      '/ 걷은 공금: ${_currencySymbol(baseCurrency)} ${totalBudget.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
