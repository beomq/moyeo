import 'package:flutter/material.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/core/theme/press_mark.dart';

import '../../../../core/util/currency_util.dart';

class ExpenseSplitMemberCard extends StatelessWidget {
  final TripMember? member;
  final String? displayName;
  final Expense expense;
  final double? share;
  final String? storedAmount;
  final String? receiptStatus;
  final bool settled;
  final bool isExcluded;
  final bool isMemberPayer;
  final bool isLoading;
  final bool canToggle;
  final VoidCallback? onToggle;

  const ExpenseSplitMemberCard({
    super.key,
    required TripMember this.member,
    required this.expense,
    required double this.share,
    required this.settled,
    required this.isExcluded,
    required this.isMemberPayer,
    required this.isLoading,
    required this.canToggle,
    required VoidCallback this.onToggle,
  }) : displayName = null,
       storedAmount = null,
       receiptStatus = null;

  const ExpenseSplitMemberCard.record({
    super.key,
    required this.member,
    this.displayName,
    required this.expense,
    required String this.storedAmount,
    required String this.receiptStatus,
    required this.settled,
    required this.isMemberPayer,
    required this.isLoading,
    required this.onToggle,
  }) : share = null,
       isExcluded = false,
       canToggle = onToggle != null;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final name = displayName ?? member?.name ?? '알 수 없는 멤버';
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
      padding: AppSpacing.all16,
      decoration: BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.s12,
        runSpacing: AppSpacing.s6,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppAvatar(
                avatarUrl: member?.avatarUrl,
                name: name,
                radius: 20,
                backgroundColor: AppColors.of(context).primary.withAlpha(20),
                textStyle: AppTextStyles.caption.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Gaps.w12,
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          name,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                        if (isMemberPayer) ...[
                          Gaps.w6,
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
                              '결제인',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).primary,
                              ),
                            ),
                          ),
                        ],
                        if (isExcluded) ...[
                          Gaps.w6,
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.s6,
                              vertical: AppSpacing.s2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '대상제외',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Gaps.h2,
                    Text(
                      receiptStatus ??
                          (isExcluded ? '이 멤버는 정산에서 제외되었습니다.' : '각자 지분율'),
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: AppColors.of(context).textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                storedAmount ??
                    CurrencyUtil.formatAmount(
                      isExcluded ? 0 : share!,
                      expense.currency,
                    ),
                style: AppTextStyles.bodyMedium.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color:
                      isExcluded
                          ? AppColors.of(context).textSecondary
                          : AppColors.of(context).textPrimary,
                ),
              ),
              if (!isMemberPayer && !isExcluded && canToggle)
                TextButton(
                  onPressed: isLoading ? null : onToggle,
                  style: TextButton.styleFrom(
                    backgroundColor:
                        settled
                            ? AppColors.of(context).successLight
                            : AppColors.of(context).buttonBackground,
                    foregroundColor:
                        settled ? AppColors.of(context).success : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ).withPressMark(context),
                  child: Text(
                    settled ? '수납 취소' : '직접 수납 확인',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color:
                          settled
                              ? AppColors.of(context).success
                              : Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
