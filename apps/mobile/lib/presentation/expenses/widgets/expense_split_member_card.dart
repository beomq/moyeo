import 'package:flutter/material.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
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
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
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
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.of(context).primary,
                          ),
                        )
                        : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          member.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                        if (isMemberPayer) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.of(
                                context,
                              ).primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '결제인',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).primary,
                              ),
                            ),
                          ),
                        ],
                        if (isExcluded) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '대상제외',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.of(context).textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isExcluded ? '이 멤버는 정산에서 제외되었습니다.' : '각자 지분율',
                      style: TextStyle(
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
                    style: TextStyle(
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
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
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
                          style: TextStyle(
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
