import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/core/theme/press_mark.dart';

/// Shows the manual review surface using only currencies derived from cities
/// currently selected for this trip.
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
          '기준 통화 변경은 여행 소유자만 할 수 있습니다.',
          style: AppTextStyles.bodyMedium,
        ),
      );
    }
    final catalogAsync = ref.watch(currencyCatalogProvider);
    final ledgersAsync = ref.watch(tripCurrencyLedgersProvider(tripId));
    final destinationCurrenciesAsync = ref.watch(
      tripDestinationCurrenciesProvider(tripId),
    );
    if (currencyLoadFailed(catalogAsync) ||
        currencyLoadFailed(ledgersAsync) ||
        currencyLoadFailed(destinationCurrenciesAsync)) {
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
    final destinationCurrencies = currencyDataOrNull(
      destinationCurrenciesAsync,
    );
    if (catalog == null || ledgers == null || destinationCurrencies == null) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final ledgerCurrencies = {
      workspace.trip.baseCurrency,
      ...ledgers.map((ledger) => ledger.originalCurrency),
    };
    final activeCurrencies = {
      for (final entry in catalog)
        if (entry.active) entry.code,
    };
    final choices =
        destinationCurrencies
            .map((currency) => currency.trim().toUpperCase())
            .where(activeCurrencies.contains)
            .toSet()
            .toList()
          ..sort();
    final ledgerIds = ledgers.map((ledger) => ledger.expenseId).toSet();
    final blockedLegacyCount =
        workspace.expenses.where((expense) {
          if (expense.visibility == ExpenseVisibility.private) return false;
          return !ledgerIds.contains(expense.id) ||
              (expense.paymentType == 'personal' &&
                  expense.splitMembers.isEmpty);
        }).length;
    final actionState = ref.watch(globalCurrencyActionsProvider(tripId));
    final actions = ref.read(globalCurrencyActionsProvider(tripId).notifier);
    if (actionState.selectedBaseCurrency == null) {
      Future.microtask(
        () => actions.beginBaseChange(
          currentBaseCurrency: workspace.trip.baseCurrency,
          currencies: ledgerCurrencies,
        ),
      );
    }
    final selected =
        actionState.selectedBaseCurrency ?? workspace.trip.baseCurrency;
    final explicitlyChanged = selected != workspace.trip.baseCurrency;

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
          Text('기준 통화 변경', style: AppTextStyles.titleMedium),
          Gaps.h8,
          Text(
            '원금액과 통화 라벨은 그대로 유지합니다. 변경을 누르면 서버 검토를 생성한 뒤 같은 검토 건만 적용합니다.',
            style: AppTextStyles.bodySmall.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          Gaps.h16,
          if (!choices.contains(workspace.trip.baseCurrency)) ...[
            InputDecorator(
              decoration: const InputDecoration(labelText: '현재 기준 통화'),
              child: Text(workspace.trip.baseCurrency),
            ),
            Gaps.h6,
            Text(
              '현재 통화는 선택한 여행 도시의 통화가 아니므로 그대로 표시만 합니다. 새 통화를 직접 선택해야 변경됩니다.',
              style: AppTextStyles.caption.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            Gaps.h12,
          ],
          _CurrencySelector(
            choices: choices,
            selected: explicitlyChanged ? selected : null,
            enabled: !actionState.isSaving,
            onSelected: actions.selectBaseCurrency,
          ),
          if (choices.isEmpty) ...[
            Gaps.h8,
            Text(
              '선택한 여행 도시에서 사용할 수 있는 통화를 찾지 못했습니다. 여행 도시를 먼저 확인해 주세요.',
              style: AppTextStyles.caption.copyWith(
                color: context.colors.warning,
              ),
            ),
          ],
          Gaps.h16,
          for (final currency in ledgerCurrencies)
            if (currency != selected) ...[
              TextFormField(
                key: ValueKey('base-review-rate-$currency-$selected'),
                initialValue: actionState.baseRateTexts[currency] ?? '',
                enabled: !actionState.isSaving,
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
            '직접 입력 환율은 자동 시세가 아닙니다. 수동 검토 없이 적용할 수 없습니다.',
            style: AppTextStyles.caption.copyWith(
              color: context.colors.warning,
            ),
          ),
          if (blockedLegacyCount > 0) ...[
            Gaps.h12,
            Text(
              '환율 출처 또는 분담 정보가 없는 이전 지출 $blockedLegacyCount건이 있어 기준 통화를 변경할 수 없습니다. 해당 지출을 먼저 검토해 주세요.',
              key: const ValueKey('base-change-legacy-block'),
              style: AppTextStyles.bodySmall.copyWith(
                color: context.colors.danger,
              ),
            ),
          ],
          if (actionState.message != null) ...[
            Gaps.h12,
            Text(
              actionState.message!,
              key: const ValueKey('base-change-error'),
              style: AppTextStyles.bodySmall.copyWith(
                color: context.colors.danger,
              ),
            ),
          ],
          Gaps.h20,
          FilledButton(
            key: const ValueKey('base-change-submit'),
            onPressed:
                actionState.isSaving ||
                        !explicitlyChanged ||
                        !choices.contains(selected) ||
                        blockedLegacyCount > 0
                    ? null
                    : () => _change(context, actions),
            child: Text(actionState.isSaving ? '변경 중...' : '기준 통화 변경'),
          ),
        ],
      ),
    );
  }

  Future<void> _change(
    BuildContext context,
    GlobalCurrencyActions actions,
  ) async {
    final result = await actions.changeBaseCurrency();
    if (!context.mounted) return;
    result.when(
      success: (_) => Navigator.pop(context),
      failure:
          (error) => ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('기준 통화 변경 실패: ${_errorText(error)}')),
          ),
    );
  }
}

class _CurrencySelector extends StatelessWidget {
  const _CurrencySelector({
    required this.choices,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final List<String> choices;
  final String? selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => InkWell(
    key: const ValueKey('base-currency-selector'),
    onTap:
        enabled && choices.isNotEmpty
            ? () async {
              final value = await showModalBottomSheet<String>(
                context: context,
                useSafeArea: true,
                builder:
                    (sheetContext) => ListView(
                      shrinkWrap: true,
                      padding: AppSpacing.all16,
                      children: [
                        Text('새 기준 통화 선택', style: AppTextStyles.titleMedium),
                        Gaps.h8,
                        for (final currency in choices)
                          CheckboxListTile(
                            overlayColor: PressMark.none,
                            key: ValueKey('base-currency-choice-$currency'),
                            value: currency == selected,
                            title: Text(currency),
                            onChanged:
                                (_) => Navigator.pop(sheetContext, currency),
                          ),
                      ],
                    ),
              );
              if (value != null) onSelected(value);
            }
            : null,
    borderRadius: BorderRadius.circular(8),
    child: InputDecorator(
      decoration: const InputDecoration(
        labelText: '새 기준 통화',
        suffixIcon: Icon(Icons.keyboard_arrow_down),
      ),
      child: Text(selected ?? '여행 도시 통화에서 선택'),
    ),
  );
}

String _errorText(Exception error) {
  final text = error.toString();
  return text.startsWith('Exception: ') ? text.substring(11) : text;
}
