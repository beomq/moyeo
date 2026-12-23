import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_component_themes.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/fx_quote.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

class TripCurrencyPanel extends ConsumerWidget {
  const TripCurrencyPanel({super.key, required this.workspace});

  final TripWorkspace workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripId = workspace.trip.id;
    final catalogAsync = ref.watch(currencyCatalogProvider);
    final draftsAsync = ref.watch(tripCurrencyDraftsProvider(tripId));
    if (currencyLoadFailed(catalogAsync) || currencyLoadFailed(draftsAsync)) {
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
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null || viewer.userId != draft.createdBy) return;
    final provider = globalCurrencyActionsProvider(workspace.trip.id);
    if (ref.read(provider).isSaving) return;
    final actions = ref.read(provider.notifier);
    final source = draft.originalCurrency;
    final target = workspace.trip.baseCurrency;
    actions.beginFinalizeDraft(draft, target);
    final initialQuote = FxQuote.toQuote(
      ref.read(provider).finalizeRateText,
      source,
      target,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => Consumer(
            builder: (_, dialogRef, _) {
              final actionState = dialogRef.watch(provider);
              if (!context.mounted ||
                  dialogRef.watch(currentWorkspaceViewerProvider) != viewer ||
                  actionState.draftToFinalize != draft) {
                // Hide the text immediately, then remove only this route.
                final route = ModalRoute.of(dialogContext);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (route != null && route.isActive) {
                    route.navigator?.removeRoute(route);
                  }
                });
                return const SizedBox.shrink();
              }
              return AlertDialog(
                title: const Text('환율 초안 확정'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$source 원금은 그대로 유지됩니다.'),
                    Gaps.h12,
                    if (source != target)
                      TextFormField(
                        key: ValueKey('draft-fx-rate-${draft.id}'),
                        initialValue: initialQuote,
                        onChanged: (text) {
                          if (dialogRef.read(currentWorkspaceViewerProvider) !=
                              viewer) {
                            return;
                          }
                          try {
                            actions.setFinalizeRate(
                              FxQuote.toPerUnit(text.trim(), source, target),
                            );
                          } on FormatException {
                            // Keep partial edits in the field, not as a rate.
                            actions.setFinalizeRate('');
                          }
                        },
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText:
                              '${FxQuote.unit(source, target)} $source = $target',
                          helperText: '입력한 환율은 검토 대상입니다.',
                          helperMaxLines: 2,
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
    if (!context.mounted ||
        ref.read(currentWorkspaceViewerProvider) != viewer ||
        ref.read(provider).draftToFinalize != draft) {
      return;
    }
    if (confirmed != true) {
      actions.setFinalizeRate('');
      return;
    }
    final result = await actions.finalizeDraft(
      catalog: catalog,
      baseCurrency: target,
    );
    if (!context.mounted ||
        ref.read(currentWorkspaceViewerProvider) != viewer) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    void retryRead() {
      if (container.read(currentWorkspaceViewerProvider) != viewer) return;
      container
          .read(currentUserTripWorkspaceProvider(draft.tripId).notifier)
          .retryFailedReads();
    }

    final message = ref.read(provider).message;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        // A queued notice may first appear after the viewer has changed.
        content: Consumer(
          builder: (context, noticeRef, _) {
            if (noticeRef.watch(currentWorkspaceViewerProvider) != viewer) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted && messenger.mounted) {
                  messenger.removeCurrentSnackBar();
                }
              });
              return const SizedBox.shrink();
            }
            return Text(
              result.when(
                success: (_) => message ?? '환율 초안을 확정했습니다.',
                failure: (error) => '초안 확정 실패: $error',
              ),
            );
          },
        ),
        action:
            message == null
                ? null
                : SnackBarAction(label: '다시 불러오기', onPressed: retryRead),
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
