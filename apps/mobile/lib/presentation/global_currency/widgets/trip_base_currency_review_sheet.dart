import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';

/// Parent-owned workspace settings can call this without directly editing the
/// trip base currency. The sheet performs the required preview/apply sequence.
Future<void> showTripBaseCurrencyReviewSheet({
  required BuildContext context,
  required TripWorkspace workspace,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _TripBaseCurrencyReviewSheet(workspace: workspace),
);

class _TripBaseCurrencyReviewSheet extends ConsumerWidget {
  const _TripBaseCurrencyReviewSheet({required this.workspace});
  final TripWorkspace workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripId = workspace.trip.id;
    final isOwner =
        resolveTripMemberAccess(
          workspace,
          ref.watch(currentUserProvider)?.id,
        ).isOwner;
    if (!isOwner) {
      return Padding(
        padding: AppSpacing.all24,
        child: Text(
          '기준 통화 변경 검토는 여행 소유자만 할 수 있습니다.',
          style: AppTextStyles.bodyMedium,
        ),
      );
    }
    final catalogAsync = ref.watch(currencyCatalogProvider);
    final ledgersAsync = ref.watch(tripCurrencyLedgersProvider(tripId));
    if (currencyLoadFailed(catalogAsync) || currencyLoadFailed(ledgersAsync)) {
      return SizedBox(
        height: 180,
        child: Center(
          child: OutlinedButton(
            onPressed:
                () =>
                    ref
                        .read(globalCurrencyActionsProvider(tripId).notifier)
                        .retryCurrencyData(),
            child: const Text('통화 정보 다시 시도'),
          ),
        ),
      );
    }
    final catalog = currencyDataOrNull(catalogAsync);
    final ledgers = currencyDataOrNull(ledgersAsync);
    if (catalog == null || ledgers == null) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final currencies = {
      workspace.trip.baseCurrency,
      ...ledgers.map((ledger) => ledger.originalCurrency),
    };
    final actionState = ref.watch(globalCurrencyActionsProvider(tripId));
    final actions = ref.read(globalCurrencyActionsProvider(tripId).notifier);
    if (actionState.selectedBaseCurrency == null) {
      Future.microtask(
        () => actions.beginBaseChange(
          currentBaseCurrency: workspace.trip.baseCurrency,
          currencies: currencies,
        ),
      );
    }
    final selected =
        actionState.selectedBaseCurrency ?? workspace.trip.baseCurrency;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s24,
        AppSpacing.s24,
        AppSpacing.s24,
        MediaQuery.viewInsetsOf(context).bottom + AppSpacing.s24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('기준 통화 변경 검토', style: AppTextStyles.titleMedium),
          Gaps.h8,
          Text(
            '원금액과 통화는 그대로 유지합니다. 직접 환율을 검토한 뒤에만 적용됩니다.',
            style: AppTextStyles.bodySmall.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          Gaps.h16,
          DropdownButtonFormField<String>(
            key: ValueKey('base-review-$selected'),
            initialValue: selected,
            decoration: const InputDecoration(labelText: '새 기준 통화'),
            items:
                catalog
                    .where((entry) => entry.active)
                    .map(
                      (entry) => DropdownMenuItem(
                        value: entry.code,
                        child: Text(entry.code),
                      ),
                    )
                    .toList(),
            onChanged:
                actionState.isSaving
                    ? null
                    : (value) {
                      if (value != null) actions.selectBaseCurrency(value);
                    },
          ),
          Gaps.h16,
          for (final currency in currencies)
            if (currency != selected) ...[
              TextFormField(
                key: ValueKey('base-review-rate-$currency-$selected'),
                initialValue: actionState.baseRateTexts[currency] ?? '',
                onChanged: (value) => actions.setBaseRate(currency, value),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: '1 $currency = $selected',
                ),
              ),
              Gaps.h12,
            ],
          Text(
            '직접 입력 환율은 오래된 시세 여부를 보장하지 않습니다. 적용 전 수동 검토가 필요합니다.',
            style: AppTextStyles.caption.copyWith(
              color: context.colors.warning,
            ),
          ),
          Gaps.h20,
          OutlinedButton(
            onPressed:
                actionState.isSaving ? null : () => _preview(context, actions),
            child: const Text('미리보기 생성'),
          ),
          Gaps.h8,
          FilledButton(
            onPressed:
                actionState.isSaving || actionState.baseChangeReviewId == null
                    ? null
                    : () => _apply(context, actions),
            child: const Text('명시적으로 적용'),
          ),
        ],
      ),
    );
  }

  Future<void> _preview(
    BuildContext context,
    GlobalCurrencyActions actions,
  ) async {
    final result = await actions.previewBaseChange();
    if (!context.mounted) return;
    result.when(
      success:
          (_) => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('변경 미리보기를 생성했습니다. 내용을 확인해 주세요.')),
          ),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('검토 실패: $error'))),
    );
  }

  Future<void> _apply(
    BuildContext context,
    GlobalCurrencyActions actions,
  ) async {
    final result = await actions.applyBaseChange();
    if (!context.mounted) return;
    result.when(
      success: (_) => Navigator.pop(context),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('적용 실패: $error'))),
    );
  }
}
