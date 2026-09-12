import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_component_themes.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

class TripCurrencySummaryCard extends StatelessWidget {
  const TripCurrencySummaryCard({
    super.key,
    required this.summary,
    required this.baseExponent,
    required this.legacyOrMissingShareCount,
    this.isOwner = false,
    this.onChangeBaseCurrency,
  });

  final TripCurrencySummary summary;
  final int baseExponent;
  final int legacyOrMissingShareCount;
  final bool isOwner;
  final VoidCallback? onChangeBaseCurrency;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final complete = summary.isComplete && legacyOrMissingShareCount == 0;
    return Semantics(
      liveRegion: !complete,
      container: true,
      label: complete ? '확정 통화 합계' : '합계 불완전',
      child: Container(
        padding: AppSpacing.all20,
        decoration: BoxDecoration(
          color: complete ? colors.surface : colors.warningLight,
          borderRadius: BorderRadius.circular(AppComponentThemes.radiusCard),
          border: Border.all(color: complete ? colors.border : colors.warning),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    complete ? '확정 통화 합계' : '합계 불완전',
                    style: AppTextStyles.titleMedium.copyWith(
                      color: complete ? colors.textPrimary : colors.warning,
                    ),
                  ),
                ),
                if (isOwner && onChangeBaseCurrency != null)
                  TextButton(
                    onPressed: onChangeBaseCurrency,
                    child: const Text('기준 통화 검토'),
                  ),
              ],
            ),
            Gaps.h8,
            Text(
              formatMinorAmount(
                summary.confirmedTotalMinor,
                summary.baseCurrency,
                baseExponent,
              ),
              style: AppTextStyles.titleLarge.copyWith(
                color: colors.textPrimary,
              ),
            ),
            if (!complete) ...[
              Gaps.h8,
              Text(
                '환율 초안 ${summary.draftCount}건과 이전 기록/분담 누락 '
                '$legacyOrMissingShareCount건은 합계에서 제외될 수 있습니다.',
                style: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
