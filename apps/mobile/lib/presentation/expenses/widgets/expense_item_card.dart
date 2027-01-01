// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import '../../../../data/models/global_currency_models.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar_stack.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import '../../../../core/util/currency_util.dart';

import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_badges.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class ExpenseItemCard extends StatelessWidget {
  final Expense expense;
  final TripWorkspace workspace;
  final String userBaseCurrency;
  final Map<String, double>? rates;
  final ExpenseCurrencyLedger? currencyLedger;
  final bool currencyLedgerLookupComplete;
  final List<CurrencyCatalogEntry>? currencyCatalog;
  final SettlementRead? read;
  final ExpenseAccess? access;

  ExpenseItemCard({
    super.key,
    required this.expense,
    required this.workspace,
    required this.userBaseCurrency,
    required this.rates,
    this.currencyLedger,
    this.currencyLedgerLookupComplete = false,
    this.currencyCatalog,
    this.read,
    this.access,
  });

  String _getMemberName(String userId) {
    final member = workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  int? _catalogExponent(String code) =>
      currencyCatalog
          ?.where((entry) => entry.code == code)
          .firstOrNull
          ?.exponent;

  void _showSplitEditor(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppDecorations.radiusXLarge),
        ),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s20,
                  AppSpacing.s12,
                  AppSpacing.s20,
                  AppSpacing.s20,
                ),
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              margin: const EdgeInsets.only(
                                bottom: AppSpacing.s16,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade300,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '정산 세부 세팅',
                                style: AppTextStyles.titleMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.of(context).textPrimary,
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.close,
                                  color: AppColors.of(context).textSecondary,
                                ),
                                onPressed: () => Navigator.pop(context),
                              ),
                            ],
                          ),
                          Gaps.h16,
                          ExpenseSplitEditor(
                            expense: expense,
                            workspace: workspace,
                            onSaved: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // The visited tab owns the viewer generation; a retained row must not load it.
    final read = this.read;
    final access = identical(this.access?.read, read) ? this.access : null;
    final connected = read != null || this.access != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final status = expense.settlementStatus ?? 'unsplit';
    final row = read?.byExpenseId[expense.id];
    if (connected &&
        (read?.current != true || !identical(row?.expense, expense))) {
      return const Text('경비 정보 확인 필요');
    }
    final requiresLegacyReview =
        currencyLedgerLookupComplete &&
        expense.visibility == ExpenseVisibility.trip &&
        currencyLedger == null;
    final originalCurrency =
        currencyLedger?.originalCurrency ?? expense.currency;
    final label =
        requiresLegacyReview
            ? '이전 기록 검토'
            : row != null
            ? expenseSettlementLabel(row, read!)
            : isLocalExpenseExcluded(expense)
            ? '정산 제외'
            : status == 'settled'
            ? '정산 완료'
            : '정산 전';
    final settled =
        status == 'settled' &&
        !requiresLegacyReview &&
        (row == null || read!.questions(row).isEmpty);
    final statusColor = settled ? colors.success : colors.warning;
    final exponent =
        read?.catalog[originalCurrency]?.exponent ??
        _catalogExponent(originalCurrency);
    final approximateDisplay =
        currencyLedger == null &&
                currencyLedgerLookupComplete &&
                expense.visibility == ExpenseVisibility.private
            ? ApproximateCurrencyDisplay.fromPrivatePurchase(expense, read)
            : currencyLedger == null
            ? ApproximateCurrencyDisplay.fromMajor(
              originalAmount: expense.totalAmount,
              originalCurrency: originalCurrency,
              displayCurrency: 'KRW',
              ratesBaseCurrency: userBaseCurrency,
              rates: rates,
            )
            : currencyLedger!.baseCurrency == 'KRW'
            ? ApproximateCurrencyDisplay.fromWonSnapshot(
              originalAmountMinor: currencyLedger!.originalAmountMinor,
              originalExponent: exponent,
              fx: currencyLedger!.fx,
            )
            : exponent == null
            ? null
            : ApproximateCurrencyDisplay.resolve(
              originalAmountMinor: currencyLedger!.originalAmountMinor,
              originalExponent: exponent,
              originalCurrency: originalCurrency,
              displayCurrency: 'KRW',
              ratesBaseCurrency: userBaseCurrency,
              rates: rates,
            );

    final splitMemberIds = row?.participants.keys ?? expense.splitMembers;
    const payerSize = 11.0;
    final enlargedPayer =
        MediaQuery.textScalerOf(context).scale(payerSize) > payerSize;

    void openDetail() =>
        context.pushExpenseDetail(workspace.trip.id, expense.id);

    return RepaintBoundary(
      child: Semantics(
        onTap: openDetail,
        child: Card(
          elevation: 0,
          color: AppColors.of(context).surface,
          margin: const EdgeInsets.only(bottom: AppSpacing.s12),
          shape: RoundedRectangleBorder(
            borderRadius: AppDecorations.borderLarge,
            side: BorderSide(
              color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
            ),
          ),
          child: PressInk(
            onTap: openDetail,
            decoration: BoxDecoration(borderRadius: AppDecorations.borderLarge),
            excludeFromSemantics: true,
            child: TouchArea(
              padding: AppSpacing.all16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 제목 + 뱃지 | 원래 통화 금액
                  LayoutBuilder(
                    builder:
                        (context, constraints) => Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _TitleAndBadge(
                                    title: Text(
                                      expense.title,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: colors.textPrimary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    badge: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpacing.s6,
                                        vertical: AppSpacing.s2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withAlpha(26),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        label,
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: context.expenseLabel(
                                            statusColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Gaps.h4,
                                  Text(
                                    '${expense.expenseDate.split('T').first} · ${access != null ? access.members[expense.paidBy]?.name ?? '알 수 없는 멤버' : _getMemberName(expense.paidBy)}',
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: payerSize,
                                      color: colors.textSecondary,
                                    ),
                                    maxLines: enlargedPayer ? 2 : 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            Gaps.w12,
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * .52,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    currencyLedger == null
                                        ? CurrencyUtil.formatAmountWithCode(
                                          expense.totalAmount,
                                          expense.currency,
                                          exponent: exponent,
                                        )
                                        : exponent == null
                                        ? '원금 통화 단위 확인 필요'
                                        : formatMinorAmount(
                                          currencyLedger!.originalAmountMinor,
                                          currencyLedger!.originalCurrency,
                                          exponent,
                                        ),
                                    textAlign: TextAlign.end,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  if (requiresLegacyReview)
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: AppSpacing.s32 * 4,
                                      ),
                                      child: Text(
                                        '이전 기록 · 실시간 환산은 정산값이 아니에요',
                                        textAlign: TextAlign.end,
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 11,
                                          color: context.expenseLabel(
                                            colors.warning,
                                          ),
                                        ),
                                      ),
                                    )
                                  else if (originalCurrency != 'KRW')
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: AppSpacing.s32 * 4,
                                      ),
                                      child: Text(
                                        approximateDisplay?.label ??
                                            'KRW 환산 정보 없음',
                                        textAlign: TextAlign.end,
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 11,
                                          color:
                                              approximateDisplay?.isAvailable ==
                                                      true
                                                  ? colors.textSecondary
                                                  : context.expenseLabel(
                                                    colors.warning,
                                                  ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                  ),
                  Gaps.h6,
                  ExpenseBadges(expense: expense, row: row),
                  // 참여 멤버 아바타 + 설정 아이콘
                  if (row?.isShared ?? (expense.paymentType == 'personal')) ...[
                    Gaps.h10,
                    const Divider(height: 1),
                    Gaps.h10,
                    Row(
                      children: [
                        AppAvatarStack(
                          items:
                              splitMemberIds
                                  .map(
                                    (id) =>
                                        connected
                                            ? access?.members[id]
                                            : workspace.members
                                                .where((m) => m.id == id)
                                                .firstOrNull,
                                  )
                                  .where((m) => m != null)
                                  .map(
                                    (m) => AppAvatarItem(
                                      avatarUrl: m!.avatarUrl,
                                      name: m.name,
                                    ),
                                  )
                                  .toList(),
                          radius: 12,
                          overlap: 10,
                          borderColor: colors.background,
                        ),
                        const Spacer(),
                        if (status != 'settled' &&
                            currencyLedgerLookupComplete &&
                            (!connected ||
                                row != null && access?.canEdit(row) == true) &&
                            currencyLedger == null)
                          TouchTarget(
                            child: IconButton(
                              onPressed: () => _showSplitEditor(context),
                              icon: Icon(
                                Icons.edit_note,
                                size: 20,
                                color: AppColors.of(context).primary,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleAndBadge extends StatelessWidget {
  const _TitleAndBadge({required this.title, required this.badge});
  final Widget title;
  final Widget badge;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, constraints) =>
            constraints.maxWidth < MediaQuery.textScalerOf(context).scale(120)
                ? Wrap(
                  spacing: AppSpacing.s6,
                  runSpacing: AppSpacing.s2,
                  children: [title, badge],
                )
                : Row(
                  children: [
                    Expanded(child: title),
                    Gaps.w6,
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .66,
                      ),
                      child: badge,
                    ),
                  ],
                ),
  );
}
