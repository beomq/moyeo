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
          const Text(
            '카테고리별 지출 통계',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          Gaps.h16,
          stats.isLoading
              ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(12.0),
                  child: LoadingIndicator(),
                ),
              )
              : (stats.totalSpending == 0
                  ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12.0),
                      child: Text(
                        '등록된 지출 내역이 없습니다.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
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
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${CurrencyUtil.formatAmount(amount, stats.baseCurrency)} ($percentage%)',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Gaps.h6,
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppColors.catBackground,
                      borderRadius: BorderRadius.circular(4),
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
                          borderRadius: BorderRadius.circular(4),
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
