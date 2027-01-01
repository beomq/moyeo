import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';

class PastTravelModeScreen extends StatelessWidget {
  const PastTravelModeScreen({
    super.key,
    required this.onQuick,
    required this.onDetailed,
  });

  final VoidCallback onQuick;
  final VoidCallback onDetailed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: const Text('과거 여행 기록'),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.s24),
          children: [
            Text('어떻게 기록할까요?', style: AppTextStyles.titleLarge),
            Gaps.h8,
            Text(
              '기억나는 만큼만 시작하고 나중에 언제든 수정할 수 있어요.',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
            Gaps.h24,
            _ModeCard(
              key: const ValueKey('past-mode-quick'),
              icon: Icons.bolt_outlined,
              title: '빠르게 기록',
              description: '같은 여행에서 방문한 도시를 한 번에 기록해요. 날짜는 나중에 추가할 수 있어요.',
              onTap: onQuick,
            ),
            Gaps.h12,
            _ModeCard(
              key: const ValueKey('past-mode-detailed'),
              icon: Icons.calendar_month_outlined,
              title: '날짜와 함께 자세히 기록',
              description: '하루, 연월 또는 연도 단위로 여행 기간과 여러 도시를 기록해요.',
              onTap: onDetailed,
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AppCard(
      onTap: onTap,
      padding: AppSpacing.all20,
      child: Row(
        children: [
          Icon(icon, color: colors.primary, size: 28),
          Gaps.w16,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.titleMedium),
                Gaps.h4,
                Text(
                  description,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
        ],
      ),
    );
  }
}
