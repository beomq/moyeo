import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_component_themes.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_summary_card.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';

class TripCurrencyPanel extends ConsumerWidget {
  const TripCurrencyPanel({super.key, required this.workspace});

  final TripWorkspace workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripId = workspace.trip.id;
    final catalogAsync = ref.watch(currencyCatalogProvider);
    final ledgersAsync = ref.watch(tripCurrencyLedgersProvider(tripId));
    final draftsAsync = ref.watch(tripCurrencyDraftsProvider(tripId));
    final summaryAsync = ref.watch(tripCurrencySummaryProvider(tripId));
    if (currencyLoadFailed(catalogAsync) ||
        currencyLoadFailed(ledgersAsync) ||
        currencyLoadFailed(draftsAsync) ||
        currencyLoadFailed(summaryAsync)) {
      return Container(
        padding: AppSpacing.all16,
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(AppComponentThemes.radiusCard),
          border: Border.all(color: context.colors.danger),
        ),
        child: Column(
          children: [
            Text('통화 원장을 불러오지 못했습니다.', style: AppTextStyles.bodySmall),
            Gaps.h8,
            OutlinedButton(
              onPressed:
                  () =>
                      ref
                          .read(globalCurrencyActionsProvider(tripId).notifier)
                          .retryCurrencyData(),
              child: const Text('다시 시도'),
            ),
          ],
        ),
      );
    }
    final catalog = currencyDataOrNull(catalogAsync);
    final ledgers = currencyDataOrNull(ledgersAsync);
    final drafts = currencyDataOrNull(draftsAsync);
    final summary = currencyDataOrNull(summaryAsync);
    final loading =
        catalog == null || ledgers == null || drafts == null || summary == null;
    if (loading) {
      return Container(
        height: 88,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(AppComponentThemes.radiusCard),
          border: Border.all(color: context.colors.border),
        ),
        child: const CircularProgressIndicator(),
      );
    }

    final baseExponent = _exponent(catalog, summary.baseCurrency);
    final ledgerIds = ledgers.map((ledger) => ledger.expenseId).toSet();
    final incompleteLegacy =
        workspace.expenses.where((expense) {
          if (expense.visibility == ExpenseVisibility.private) return false;
          return !ledgerIds.contains(expense.id) ||
              (expense.paymentType == 'personal' &&
                  expense.splitMembers.isEmpty);
        }).length;
    final isOwner =
        resolveTripMemberAccess(
          workspace,
          ref.watch(currentUserProvider)?.id,
        ).isOwner;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TripCurrencySummaryCard(
          summary: summary,
          baseExponent: baseExponent,
          legacyOrMissingShareCount: incompleteLegacy,
          isOwner: isOwner,
          onChangeBaseCurrency:
              isOwner
                  ? () => _showBaseChange(context, ref, catalog, ledgers)
                  : null,
        ),
        if (drafts.isNotEmpty) ...[
          Gaps.h12,
          for (final draft in drafts) ...[
            _DraftCard(
              draft: draft,
              exponent: _exponent(catalog, draft.originalCurrency),
              payerName: _memberName(draft.paidBy),
              onFinalize: () => _showFinalize(context, ref, draft, catalog),
            ),
            Gaps.h8,
          ],
        ],
      ],
    );
  }

  String _memberName(String id) =>
      workspace.members.where((member) => member.id == id).firstOrNull?.name ??
      '알 수 없는 멤버';

  Future<void> _showFinalize(
    BuildContext context,
    WidgetRef ref,
    ExpenseCurrencyDraft draft,
    List<CurrencyCatalogEntry> catalog,
  ) async {
    final actions = ref.read(
      globalCurrencyActionsProvider(workspace.trip.id).notifier,
    );
    actions.beginFinalizeDraft(draft, workspace.trip.baseCurrency);
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => Consumer(
            builder: (context, dialogRef, _) {
              final actionState = dialogRef.watch(
                globalCurrencyActionsProvider(workspace.trip.id),
              );
              final selectedDraft = actionState.draftToFinalize;
              final sameCurrency =
                  selectedDraft?.originalCurrency ==
                  workspace.trip.baseCurrency;
              return AlertDialog(
                title: const Text('환율 초안 확정'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${draft.originalCurrency} 원금액은 그대로 유지됩니다.'),
                    Gaps.h12,
                    if (!sameCurrency)
                      TextFormField(
                        key: ValueKey('draft-fx-rate-${draft.id}'),
                        initialValue: actionState.finalizeRateText,
                        onChanged: actions.setFinalizeRate,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText:
                              '1 ${draft.originalCurrency} = ${workspace.trip.baseCurrency}',
                          helperText: '직접 입력 환율은 수동 검토 대상으로 표시됩니다.',
                        ),
                      )
                    else
                      const Text('같은 통화의 실제 환율 1을 적용합니다.'),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed:
                        actionState.isSaving
                            ? null
                            : () => Navigator.pop(dialogContext, false),
                    child: const Text('취소'),
                  ),
                  FilledButton(
                    onPressed:
                        actionState.isSaving
                            ? null
                            : () => Navigator.pop(dialogContext, true),
                    child: const Text('확정'),
                  ),
                ],
              );
            },
          ),
    );
    if (confirmed != true || !context.mounted) return;
    final result = await actions.finalizeDraft(
      catalog: catalog,
      baseCurrency: workspace.trip.baseCurrency,
    );
    if (!context.mounted) return;
    result.when(
      success:
          (_) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('환율 초안을 확정했습니다.'))),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('초안 확정 실패: $error'))),
    );
  }

  Future<void> _showBaseChange(
    BuildContext context,
    WidgetRef ref,
    List<CurrencyCatalogEntry> catalog,
    List<ExpenseCurrencyLedger> ledgers,
  ) async {
    final ledgerOriginalCurrencies =
        ledgers.map((ledger) => ledger.originalCurrency).toSet();
    final actions = ref.read(
      globalCurrencyActionsProvider(workspace.trip.id).notifier,
    );
    actions.beginBaseChange(
      currentBaseCurrency: workspace.trip.baseCurrency,
      currencies: ledgerOriginalCurrencies,
    );
    await showDialog<void>(
      context: context,
      builder:
          (dialogContext) => Consumer(
            builder: (context, dialogRef, _) {
              final actionState = dialogRef.watch(
                globalCurrencyActionsProvider(workspace.trip.id),
              );
              final selected =
                  actionState.selectedBaseCurrency ??
                  workspace.trip.baseCurrency;
              return AlertDialog(
                title: const Text('기준 통화 변경 검토'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('원금액의 통화 라벨은 바꾸지 않습니다. 미리보기 후 명시적으로 적용하세요.'),
                      Gaps.h12,
                      DropdownButtonFormField<String>(
                        key: ValueKey('base-currency-$selected'),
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
                                  if (value != null) {
                                    actions.selectBaseCurrency(value);
                                  }
                                },
                      ),
                      Gaps.h12,
                      for (final currency in ledgerOriginalCurrencies)
                        if (currency != selected) ...[
                          TextFormField(
                            key: ValueKey('$currency-$selected'),
                            initialValue:
                                actionState.baseRateTexts[currency] ?? '',
                            onChanged:
                                (value) => actions.setBaseRate(currency, value),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: '1 $currency = $selected',
                            ),
                          ),
                          Gaps.h8,
                        ],
                      Text(
                        '직접 입력 환율은 오래된 시세 여부를 자동 보장하지 않습니다. 적용 전 수동 검토하세요.',
                        style: AppTextStyles.caption.copyWith(
                          color: context.colors.warning,
                        ),
                      ),
                      if (actionState.baseChangeReviewId != null) ...[
                        Gaps.h12,
                        Text(
                          '검토 ID가 생성되었습니다. 적용하면 전체 원장과 합계를 다시 불러옵니다.',
                          style: AppTextStyles.caption,
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed:
                        actionState.isSaving
                            ? null
                            : () => Navigator.pop(dialogContext),
                    child: const Text('닫기'),
                  ),
                  OutlinedButton(
                    onPressed:
                        actionState.isSaving
                            ? null
                            : () async {
                              final result = await actions.previewBaseChange();
                              if (!context.mounted) return;
                              result.when(
                                success: (_) {},
                                failure:
                                    (error) => ScaffoldMessenger.of(
                                      context,
                                    ).showSnackBar(
                                      SnackBar(content: Text('검토 실패: $error')),
                                    ),
                              );
                            },
                    child: const Text('미리보기 생성'),
                  ),
                  FilledButton(
                    onPressed:
                        actionState.isSaving ||
                                actionState.baseChangeReviewId == null
                            ? null
                            : () async {
                              final result = await actions.applyBaseChange();
                              if (!context.mounted) return;
                              result.when(
                                success: (_) => Navigator.pop(dialogContext),
                                failure:
                                    (error) => ScaffoldMessenger.of(
                                      context,
                                    ).showSnackBar(
                                      SnackBar(content: Text('적용 실패: $error')),
                                    ),
                              );
                            },
                    child: const Text('명시적으로 적용'),
                  ),
                ],
              );
            },
          ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.draft,
    required this.exponent,
    required this.payerName,
    required this.onFinalize,
  });
  final ExpenseCurrencyDraft draft;
  final int exponent;
  final String payerName;
  final VoidCallback onFinalize;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: AppSpacing.all16,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppComponentThemes.radiusCard),
        border: Border.all(color: colors.warning),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  draft.title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '환율 필요',
                style: AppTextStyles.caption.copyWith(
                  color: colors.warning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Gaps.h8,
          Text(
            formatMinorAmount(
              draft.originalAmountMinor,
              draft.originalCurrency,
              exponent,
            ),
            style: AppTextStyles.titleMedium,
          ),
          Gaps.h4,
          Text(
            '결제자 $payerName · 수혜자 ${draft.participantIds.length}명 · 합계에 포함되지 않음',
            style: AppTextStyles.caption.copyWith(color: colors.textSecondary),
          ),
          Gaps.h12,
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: onFinalize,
              child: const Text('환율 입력 및 확정'),
            ),
          ),
        ],
      ),
    );
  }
}

int _exponent(List<CurrencyCatalogEntry> catalog, String code) =>
    catalog.where((entry) => entry.code == code).firstOrNull?.exponent ?? 2;
