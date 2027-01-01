import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_component_themes.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

class TripCurrencySummaryCard extends StatelessWidget {
  const TripCurrencySummaryCard({
    super.key,
    required this.summary,
    required this.baseExponent,
    required this.legacyOrMissingShareCount,
    this.displayCurrency,
    this.ratesBaseCurrency,
    this.displayRates,
    this.isOwner = false,
    this.onChangeBaseCurrency,
  });

  final TripCurrencySummary summary;
  final int baseExponent;
  final int legacyOrMissingShareCount;
  final String? displayCurrency;
  final String? ratesBaseCurrency;
  final Map<String, double>? displayRates;

  /// Retained for source compatibility; base-currency controls no longer
  /// belong on expense surfaces.
  @Deprecated('Trip base currency is not editable from expense UI')
  final bool isOwner;
  @Deprecated('Trip base currency is not editable from expense UI')
  final VoidCallback? onChangeBaseCurrency;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final complete = summary.isComplete && legacyOrMissingShareCount == 0;
    final targetCurrency = displayCurrency;
    final approximate =
        targetCurrency == null
            ? null
            : ApproximateCurrencyDisplay.resolve(
              originalAmountMinor: summary.confirmedTotalMinor,
              originalExponent: baseExponent,
              originalCurrency: summary.baseCurrency,
              displayCurrency: targetCurrency,
              ratesBaseCurrency: ratesBaseCurrency ?? targetCurrency,
              rates: displayRates,
            );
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
            Text(
              complete ? '확정 통화 합계' : '합계 불완전',
              style: AppTextStyles.titleMedium.copyWith(
                color: complete ? colors.textPrimary : colors.warning,
              ),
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
            if (approximate != null &&
                targetCurrency != summary.baseCurrency) ...[
              Gaps.h4,
              Text(
                approximate.label,
                style: AppTextStyles.bodySmall.copyWith(
                  color:
                      approximate.isAvailable
                          ? colors.textSecondary
                          : colors.warning,
                ),
              ),
            ],
            if (!complete) ...[
              Gaps.h8,
              Text(
                '환율을 정하지 않은 경비 ${summary.draftCount}건과 이전 기록/나눈 금액 누락 '
                '$legacyOrMissingShareCount건은 합계에서 제외될 수 있어요.',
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
