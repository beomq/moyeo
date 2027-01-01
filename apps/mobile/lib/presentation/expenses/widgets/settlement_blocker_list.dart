import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/expenses/viewmodels/settlement_blockers.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';

/// 정산을 막는 경비의 목록. 무엇이 막는지와 누가 풀 수 있는지를 적고, 내가 풀 수
/// 있는 것에만 그곳을 바로 여는 버튼을 둔다.
class SettlementBlockerList extends ConsumerWidget {
  const SettlementBlockerList({
    super.key,
    required this.access,
    this.receiving = false,
  });

  final ExpenseAccess access;

  /// 이미 시작한 정산에서는 받은 돈을 표시하지 못하는 까닭이 된다.
  final bool receiving;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final labels = SettlementMemberLabels.of(access.workspace);
    final drafts =
        access.read.snapshot.reasons.contains('draft')
            ? currencyDataOrNull(
              ref.watch(tripCurrencyDraftsProvider(access.tripId)),
            )
            : null;
    final blockers = settlementBlockers(
      access,
      drafts: drafts,
      name: (id) => labels.label(id),
    );
    final stuck = blockers.any((b) => b.stuck);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            !receiving && (stuck || blockers.isEmpty)
                ? '이 여행은 아직 정산할 수 없어요'
                : '먼저 확인할 경비가 있어요',
            style: AppTextStyles.titleLarge.copyWith(color: colors.textPrimary),
          ),
        ),
        Gaps.h8,
        Text(
          blockers.isEmpty
              ? '경비 기록을 다 확인하지 못했어요. 잠시 후 다시 시도해 주세요.'
              : receiving
              ? '아래 경비를 확인할 때까지 받은 돈을 표시할 수 없어요.'
              : stuck
              ? '아래 경비 때문이에요.'
              : '아래 경비를 확인해야 모두의 금액을 맞게 나눌 수 있어요.',
          style: AppTextStyles.bodySmall.copyWith(color: colors.textSecondary),
        ),
        for (final blocker in blockers) ...[
          Gaps.h12,
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  blocker.title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                if (_when(blocker) case final line?)
                  Text(
                    line,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                Gaps.h8,
                Text(
                  blocker.why,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                if (blocker.step case final step?) ...[
                  Gaps.h12,
                  Semantics(
                    button: true,
                    label: '${blocker.title} ${_label(step)}',
                    excludeSemantics: true,
                    onTap: () => _go(context, ref, blocker),
                    child: CustomButton(
                      text: _label(step),
                      size: ButtonSize.medium,
                      onPressed: () => _go(context, ref, blocker),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String _label(BlockerStep step) => switch (step) {
    BlockerStep.setRate => '환율 정하기',
    BlockerStep.rewrite => '경비 열기',
    BlockerStep.confirmRecord || BlockerStep.reviewClosure => '확인하기',
  };

  String? _when(SettlementBlocker blocker) {
    final (date, amount) = switch (blocker) {
      (expense: final e?, draft: _, title: _, why: _, stuck: _, step: _) => (
        e.expenseDate,
        CurrencyUtil.formatAmountWithCode(e.totalAmount, e.currency),
      ),
      (expense: _, draft: final d?, title: _, why: _, stuck: _, step: _) => (
        d.expenseDate,
        formatMinorAmount(
          d.originalAmountMinor,
          d.originalCurrency,
          access.read.catalog[d.originalCurrency]?.exponent ?? 2,
        ),
      ),
      _ => (null, null),
    };
    final day = date == null ? null : DateTime.tryParse(date);
    return day == null ? null : '${day.month}월 ${day.day}일 · $amount';
  }

  void _go(BuildContext context, WidgetRef ref, SettlementBlocker blocker) {
    final id = blocker.expense?.id;
    switch (blocker.step!) {
      case BlockerStep.confirmRecord:
        context.push(AppRoutes.expenseEdit(access.tripId, id!, confirm: true));
      case BlockerStep.reviewClosure:
        context.push(
          AppRoutes.expenseDetail(access.tripId, id!, confirm: true),
        );
      case BlockerStep.rewrite:
        context.pushExpenseDetail(access.tripId, id!);
      case BlockerStep.setRate:
        showDraftRateDialog(
          context,
          ref,
          access.workspace,
          blocker.draft!,
          access.read.catalog.values.toList(),
        );
    }
  }
}
