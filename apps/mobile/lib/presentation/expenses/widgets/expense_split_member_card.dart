import 'package:flutter/material.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import '../../../../core/util/avatar_helper.dart';
import '../../../../core/util/currency_util.dart';

class ExpenseSplitMemberCard extends StatelessWidget {
  final TripMember member;
  final Expense expense;
  final double share;
  final bool settled;
  final bool isExcluded;
  final bool isMemberPayer;
  final bool isLoading;
  final bool canToggle;
  final VoidCallback onToggle;

  const ExpenseSplitMemberCard({
    super.key,
    required this.member,
    required this.expense,
    required this.share,
    required this.settled,
    required this.isExcluded,
    required this.isMemberPayer,
    required this.isLoading,
    required this.canToggle,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.of(context).primary.withAlpha(20),
                backgroundImage:
                    member.avatarUrl != null &&
                            getAvatarUrl(member.avatarUrl!).isNotEmpty
                        ? NetworkImage(getAvatarUrl(member.avatarUrl!))
                        : null,
                child:
                    member.avatarUrl == null ||
                            getAvatarUrl(member.avatarUrl!).isEmpty
                        ? Text(
                          member.name.isNotEmpty
                              ? member.name.substring(0, 1)
                              : 'M',
                          style: AppTextStyles.caption.copyWith(
                            fontWeight: FontWeight.bold,
                            color: AppColors.of(context).primary,
                          ),
                        )
                        : null,
              ),
              Gaps.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          member.name,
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
                                fontSize: 10,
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
                                fontSize: 10,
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
                      isExcluded ? '이 멤버는 정산에서 제외되었습니다.' : '각자 지분율',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: AppColors.of(context).textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    isExcluded
                        ? '0원'
                        : CurrencyUtil.formatAmount(share, expense.currency),
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color:
                          isExcluded
                              ? AppColors.of(context).textSecondary
                              : AppColors.of(context).textPrimary,
                    ),
                  ),
                  if (!isMemberPayer && !isExcluded)
                    GestureDetector(
                      onTap: canToggle && !isLoading ? onToggle : null,
                      child: Container(
                        margin: const EdgeInsets.only(top: AppSpacing.s6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color:
                              settled
                                  ? Colors.green.withValues(alpha: 0.1)
                                  : AppColors.of(context).primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          settled ? '완료 취소' : '정산 완료',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: settled ? Colors.green : Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
