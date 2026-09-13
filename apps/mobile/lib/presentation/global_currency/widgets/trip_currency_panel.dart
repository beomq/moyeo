import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_component_themes.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';

class TripCurrencyPanel extends ConsumerWidget {
  const TripCurrencyPanel({super.key, required this.workspace});

  final TripWorkspace workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripId = workspace.trip.id;
    final catalogAsync = ref.watch(currencyCatalogProvider);
    final draftsAsync = ref.watch(tripCurrencyDraftsProvider(tripId));
    if (currencyLoadFailed(catalogAsync) ||
        currencyLoadFailed(draftsAsync)) {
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
    final drafts = currencyDataOrNull(draftsAsync);
    final loading = catalog == null || drafts == null;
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

    if (drafts.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (drafts.isNotEmpty) ...[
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
