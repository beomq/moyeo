import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';

class ProfileBudgetCard extends StatelessWidget {
  final MyPageStats stats;

  const ProfileBudgetCard({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: AppSpacing.all20,
      decoration: BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: AppDecorations.borderXLarge,
        border: Border.all(
          color: AppColors.of(context).border.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ACCUMULATED BUDGET',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
          Gaps.h12,
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  '내가 부담한 누적 여행비',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
              ),
              Text(
                stats.isLoading
                    ? "..."
                    : CurrencyUtil.formatAmount(
                      stats.totalSpending,
                      stats.baseCurrency,
                    ),
                style: AppTextStyles.titleLarge.copyWith(fontSize: 20),
              ),
            ],
          ),
          Gaps.h4,
          Text(
            '정산 배분액과 내 비공개 경비 합산 · 입금/공금/미배분 제외',
            style: AppTextStyles.caption,
          ),
          if (stats.fallbackCurrencies.isNotEmpty) ...[
            Gaps.h4,
            Semantics(
              liveRegion: true,
              child: Text(
                '일부 환율은 기준 환율로 계산됨',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
