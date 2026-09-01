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
    final List<Map<String, dynamic>> items = [];
    final categoryColors = {
      '식비': const Color(0xFFEF4444),
      '쇼핑': const Color(0xFF10B981),
      '교통': const Color(0xFF3B82F6),
      '숙박': const Color(0xFFEC4899),
      '기타': const Color(0xFF9CA3AF),
    };

    stats.categorySpending.forEach((key, val) {
      final percentage =
          stats.totalSpending > 0
              ? (val / stats.totalSpending * 100).round()
              : 0;
      items.add({'category': key, 'amount': val, 'percentage': percentage});
    });

    items.sort(
      (a, b) => (b['amount'] as double).compareTo(a['amount'] as double),
    );

    return Column(
      children:
          items.map((item) {
            final category = item['category'] as String;
            final amount = item['amount'] as double;
            final percentage = item['percentage'] as int;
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
