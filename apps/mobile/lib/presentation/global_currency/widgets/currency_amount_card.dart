import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_component_themes.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

class CurrencyAmountCard extends StatelessWidget {
  const CurrencyAmountCard({
    super.key,
    required this.title,
    required this.originalAmountMinor,
    required this.originalCurrency,
    required this.originalExponent,
    required this.baseAmountMinor,
    required this.baseCurrency,
    required this.baseExponent,
    required this.fx,
    this.subtitle,
    this.onTap,
    this.displayCurrency,
    this.ratesBaseCurrency,
    this.displayRates,
  });

  final String title;
  final BigInt originalAmountMinor;
  final String originalCurrency;
  final int originalExponent;
  final BigInt baseAmountMinor;
  final String baseCurrency;
  final int baseExponent;
  final FxSnapshot fx;
  final String? subtitle;
  final VoidCallback? onTap;
  final String? displayCurrency;
  final String? ratesBaseCurrency;
  final Map<String, double>? displayRates;

  bool get _foreignWon =>
      displayCurrency == 'KRW' &&
      baseCurrency == 'KRW' &&
      originalCurrency != 'KRW';

  bool get _hasRate =>
      fx.kind == FxKind.manualActual || fx.kind == FxKind.reference;

  String? get _wonReference {
    if (!_foreignWon) return null;
    final display = ApproximateCurrencyDisplay.fromWonSnapshot(
      originalAmountMinor: originalAmountMinor,
      originalExponent: originalExponent,
      fx: fx,
    );
    return display.isAvailable ? display.label : null;
  }

  String get _rateLabel {
    if (fx.kind == FxKind.legacyUnknown || (_foreignWon && !_hasRate)) {
      return '환율 정보 없음';
    }
    final unit = FxQuote.unit(originalCurrency, baseCurrency);
    final quote = FxQuote.toQuote(fx.rate, originalCurrency, baseCurrency);
    final source = '$unit $originalCurrency';
    if (baseCurrency != 'KRW') return '$source = $quote $baseCurrency';

    final won = FxQuote.krwCeiling(amount: quote, sourceRate: 1, krwRate: 1);
    if (won == null) return '환율 정보 없음';
    final rounded = RegExp(r'\.\d*[1-9]').hasMatch(quote);
    // Keep the raw, unscaled rate on an exact ledger-only card.
    if (displayCurrency == null && unit == 1 && !rounded) {
      return '$originalCurrency 1 = KRW $won';
    }
    final amount = CurrencyUtil.formatWon(won).replaceFirst('₩', '');
    return '$source ${rounded ? '≈' : '='} $amount KRW';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final approximate =
        displayCurrency == null || _foreignWon
            ? null
            : baseCurrency == displayCurrency
            ? ApproximateCurrencyDisplay.fromKnownMinor(
              amountMinor: baseAmountMinor,
              exponent: baseExponent,
              currency: displayCurrency!,
            )
            : ApproximateCurrencyDisplay.resolve(
              originalAmountMinor: originalAmountMinor,
              originalExponent: originalExponent,
              originalCurrency: originalCurrency,
              displayCurrency: displayCurrency!,
              ratesBaseCurrency: ratesBaseCurrency ?? displayCurrency!,
              rates: displayRates,
            );
    final content = Padding(
      padding: AppSpacing.all16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Gaps.h8,
          Text(
            formatMinorAmount(
              originalAmountMinor,
              originalCurrency,
              originalExponent,
            ),
            style: AppTextStyles.titleMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
          Gaps.h4,
          Text(
            _rateLabel,
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (_wonReference case final won?) ...[
            Gaps.h4,
            Text(
              won,
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
          Gaps.h4,
          Text(
            approximate?.label ??
                formatMinorAmount(baseAmountMinor, baseCurrency, baseExponent),
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.w700,
              color:
                  approximate != null && !approximate.isAvailable
                      ? colors.warning
                      : null,
            ),
          ),
          Gaps.h4,
          Text(
            subtitle ?? fxProvenanceLabel(fx),
            style: AppTextStyles.caption.copyWith(
              color:
                  fx.kind == FxKind.reference
                      ? colors.textSecondary
                      : colors.warning,
            ),
          ),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppComponentThemes.radiusCard),
        border: Border.all(color: colors.border),
      ),
      child:
          onTap == null
              ? content
              : Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(
                    AppComponentThemes.radiusCard,
                  ),
                  onTap: onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: content,
                  ),
                ),
              ),
    );
  }
}
