// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';
import '../../../../data/models/global_currency_models.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar_stack.dart';
import '../../../../core/util/currency_util.dart';

import '../../../../core/util/settlement_helper.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_badges.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

class ExpenseItemCard extends StatelessWidget {
  final Expense expense;
  final TripWorkspace workspace;
  final String userBaseCurrency;
  final Map<String, double>? rates;
  final ExpenseCurrencyLedger? currencyLedger;
  final bool currencyLedgerLookupComplete;
  final List<CurrencyCatalogEntry>? currencyCatalog;

  ExpenseItemCard({
    super.key,
    required this.expense,
    required this.workspace,
    required this.userBaseCurrency,
    required this.rates,
    this.currencyLedger,
    this.currencyLedgerLookupComplete = false,
    this.currencyCatalog,
  });

  String _getMemberName(String userId) {
    final member = workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  int _currencyExponent(String code) =>
      currencyCatalog
          ?.where((entry) => entry.code == code)
          .firstOrNull
          ?.exponent ??
      2;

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final status = expense.settlementStatus ?? 'unsplit';
    final requiresLegacyReview =
        currencyLedgerLookupComplete &&
        expense.visibility == ExpenseVisibility.trip &&
        currencyLedger == null;
    final originalCurrency =
        currencyLedger?.originalCurrency ?? expense.currency;
    final approximateDisplay =
        currencyLedger == null
            ? ApproximateCurrencyDisplay.fromMajor(
              originalAmount: expense.totalAmount,
              originalCurrency: originalCurrency,
              displayCurrency: 'KRW',
              ratesBaseCurrency: userBaseCurrency,
              rates: rates,
            )
            : currencyLedger!.baseCurrency == 'KRW'
            ? ApproximateCurrencyDisplay.fromKnownMinor(
              amountMinor: currencyLedger!.baseAmountMinor,
              exponent: _currencyExponent('KRW'),
              currency: 'KRW',
            )
            : ApproximateCurrencyDisplay.resolve(
              originalAmountMinor: currencyLedger!.originalAmountMinor,
              originalExponent: _currencyExponent(originalCurrency),
              originalCurrency: originalCurrency,
              displayCurrency: 'KRW',
              ratesBaseCurrency: userBaseCurrency,
              rates: rates,
            );

    final splitResult = calculateExpenseSplits(
      expense: expense,
      members: workspace.members,
    );
    final splitMemberIds = splitResult.splits.keys.toList();

    return RepaintBoundary(
      child: GestureDetector(
        onTap: () {
          context.pushExpenseDetail(workspace.trip.id, expense.id);
        },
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
          child: Padding(
            padding: AppSpacing.all16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 제목 + 뱃지 | 원래 통화 금액
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  expense.title,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Gaps.w6,
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s6,
                                  vertical: AppSpacing.s2,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      status == 'settled'
                                          ? Colors.green.withAlpha(26)
                                          : Colors.orange.withAlpha(26),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  requiresLegacyReview
                                      ? '이전 기록 검토'
                                      : status == 'settled'
                                      ? '정산 완료'
                                      : '정산 전',
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        requiresLegacyReview
                                            ? colors.warning
                                            : status == 'settled'
                                            ? Colors.green
                                            : Colors.orange,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Gaps.h4,
                          Text(
                            '${expense.expenseDate.substring(0, 10)} · ${_getMemberName(expense.paidBy)}',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              color: colors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Gaps.w12,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          currencyLedger == null
                              ? CurrencyUtil.formatAmountWithCode(
                                expense.totalAmount,
                                expense.currency,
                              )
                              : formatMinorAmount(
                                currencyLedger!.originalAmountMinor,
                                currencyLedger!.originalCurrency,
                                _currencyExponent(
                                  currencyLedger!.originalCurrency,
                                ),
                              ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
                              '이전 기록 · 실시간 환산은 정산값이 아닙니다',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                color: colors.warning,
                              ),
                            ),
                          )
                        else if (originalCurrency != 'KRW')
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: AppSpacing.s32 * 4,
                            ),
                            child: Text(
                              approximateDisplay.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                color:
                                    approximateDisplay.isAvailable
                                        ? colors.textSecondary
                                        : colors.warning,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                Gaps.h6,
                ExpenseBadges(expense: expense),
                // 참여 멤버 아바타 + 설정 아이콘
                if (expense.paymentType == 'personal') ...[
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
                                      workspace.members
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
                          currencyLedger == null)
                        IconButton(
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
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
