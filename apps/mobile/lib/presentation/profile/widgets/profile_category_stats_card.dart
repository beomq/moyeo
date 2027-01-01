import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

class ProfileCategoryStatsCard extends StatelessWidget {
  final MyPageStats stats;

  const ProfileCategoryStatsCard({super.key, required this.stats});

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
            '내 지출 카테고리',
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          Gaps.h16,
          stats.isLoading
              ? const Center(
                child: Padding(
                  padding: AppSpacing.all12,
                  child: LoadingIndicator(),
                ),
              )
              : (stats.totalSpending == 0
                  ? Center(
                    child: Padding(
                      padding: AppSpacing.v12,
                      child: Text(
                        '정산 배분된 개인 경비가 없습니다.',
                        style: AppTextStyles.bodySmall,
                      ),
                    ),
                  )
                  : _buildCategoryBreakdown(context, stats)),
        ],
      ),
    );
  }

  Widget _buildCategoryBreakdown(BuildContext context, MyPageStats stats) {
    final items =
        stats.categorySpending.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    final categoryColors = {
      '식비': const Color(0xFFEF4444),
      '쇼핑': const Color(0xFF10B981),
      '교통': const Color(0xFF3B82F6),
      '숙박': const Color(0xFFEC4899),
      '기타': const Color(0xFF9CA3AF),
    };

    // 먼저 정수 부분을 배정하고, 남은 1%씩을 소수 부분이 큰 순서로 준다.
    final shares = [
      for (final item in items) item.value / stats.totalSpending * 100,
    ];
    final percentages = shares.map((share) => share.floor()).toList();
    final remaining =
        100 - percentages.fold<int>(0, (sum, value) => sum + value);
    final order = List.generate(items.length, (index) => index)..sort((a, b) {
      final difference = (shares[b] - percentages[b]).compareTo(
        shares[a] - percentages[a],
      );
      return difference == 0 ? a.compareTo(b) : difference;
    });
    for (final index in order.take(remaining)) {
      percentages[index]++;
    }

    return Column(
      children:
          items.indexed.map((entry) {
            final (index, item) = entry;
            final category = item.key;
            final amount = item.value;
            final percentage = percentages[index];
            final color = categoryColors[category] ?? const Color(0xFF9CA3AF);

            return Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.s14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        category,
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${CurrencyUtil.formatAmount(amount, stats.baseCurrency)} ($percentage%)',
                        style: AppTextStyles.caption.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  Gaps.h6,
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppColors.of(context).catBackground,
                      borderRadius: AppDecorations.borderSmall,
                      border: Border.all(
                        color: AppColors.of(
                          context,
                        ).border.withValues(alpha: 0.5),
                      ),
                    ),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: percentage / 100.0,
                      child: Container(
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: AppDecorations.borderSmall,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
    );
  }
}
