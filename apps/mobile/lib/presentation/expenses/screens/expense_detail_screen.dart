import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_detail_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_badges.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_not_found_state.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_member_card.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

class ExpenseDetailScreen extends ConsumerWidget {
  final String tripId;
  final String expenseId;

  const ExpenseDetailScreen({
    super.key,
    required this.tripId,
    required this.expenseId,
  });

  Future<void> _toggleSettled(
    BuildContext context,
    WidgetRef ref,
    TripWorkspace workspace,
    Expense expense,
    String memberId,
    bool settled,
  ) async {
    final result = await ref
        .read(
          expenseDetailViewModelProvider(
            ExpenseDetailKey(tripId: tripId, expenseId: expense.id),
          ).notifier,
        )
        .toggleSettlement(
          expense: expense,
          members: workspace.members,
          memberId: memberId,
          settled: settled,
        );
    if (!context.mounted) return;
    result.when(
      success:
          (_) => ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(settled ? '수납 확인 완료' : '수납 확인 취소')),
          ),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('수납 상태 업데이트 실패: $error'))),
    );
  }

  Future<void> _deleteExpense(
    BuildContext context,
    WidgetRef ref,
    Expense expense,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text('경비 내역 삭제'),
            content: Text('이 경비 기록을 삭제하시겠습니까?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('취소'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: Text('삭제'),
              ),
            ],
          ),
    );

    if (confirm != true) return;
    final result =
        await ref
            .read(
              expenseDetailViewModelProvider(
                ExpenseDetailKey(tripId: tripId, expenseId: expense.id),
              ).notifier,
            )
            .deleteExpense();
    if (!context.mounted) return;
    result.when(
      success: (_) => context.pop(),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('경비 삭제 실패: $error'))),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspaceState = ref.watch(currentUserTripWorkspaceProvider(tripId));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final metrics = AdaptiveLayout.of(context);
    final currentUserId = ref.watch(currentUserProvider)?.id;
    final activeExpense = workspaceState.maybeWhen(
      success:
          (workspace) =>
              workspace.expenses.where((e) => e.id == expenseId).firstOrNull,
      orElse: () => null,
    );
    final canEdit =
        activeExpense != null && activeExpense.createdBy == currentUserId;
    final detailKey = ExpenseDetailKey(tripId: tripId, expenseId: expenseId);
    final detailState = ref.watch(expenseDetailViewModelProvider(detailKey));
    final detail = ref.read(expenseDetailViewModelProvider(detailKey).notifier);
    final catalog =
        currencyDataOrNull(ref.watch(currencyCatalogProvider)) ??
        const <CurrencyCatalogEntry>[];
    final ledgers = currencyDataOrNull(
      ref.watch(tripCurrencyLedgersProvider(tripId)),
    );
    final currencyLedgerLookupComplete = ledgers != null;
    final dashboard = ref.watch(tripDashboardViewModelProvider(tripId));

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: AppColors.of(context).textPrimary,
          ),
          onPressed: () => context.pop(),
        ),
        title: Text(
          '지출 상세 내용',
          style: AppTextStyles.titleMedium.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.of(context).textPrimary,
          ),
        ),
        actions: [
          if (canEdit)
            TextButton(
              onPressed: () => context.pushExpenseEdit(tripId, expenseId),
              child: Text(
                '수정',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.of(context).primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (canEdit)
            TextButton(
              onPressed: () => _deleteExpense(context, ref, activeExpense),
              child: Text(
                '삭제',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                ),
              ),
            ),
        ],
      ),
      body: workspaceState.when(
        initial:
            () => Center(
              child: CircularProgressIndicator(
                color: AppColors.of(context).primary,
              ),
            ),
        loading:
            () => Center(
              child: CircularProgressIndicator(
                color: AppColors.of(context).primary,
              ),
            ),
        error:
            (msg) => AppErrorState(
              message: msg,
              onRetry:
                  () => ref
                      .read(currentUserTripWorkspaceProvider(tripId).notifier)
                      .loadWorkspace(tripId),
            ),
        success: (workspace) {
          final expense =
              workspace.expenses.where((e) => e.id == expenseId).firstOrNull;
          if (expense == null) {
            return const ExpenseNotFoundState();
          }

          final currencyLedger =
              ledgers
                  ?.where((ledger) => ledger.expenseId == expense.id)
                  .firstOrNull;
          final canUseLegacySplitEditor =
              currencyLedgerLookupComplete && currencyLedger == null;
          int exponent(String currency) =>
              catalog
                  .where((entry) => entry.code == currency)
                  .firstOrNull
                  ?.exponent ??
              2;
          final originalCurrency =
              currencyLedger?.originalCurrency ?? expense.currency;
          final approximateDisplay =
              currencyLedger?.baseCurrency == 'KRW'
                  ? ApproximateCurrencyDisplay.fromKnownMinor(
                    amountMinor: currencyLedger!.baseAmountMinor,
                    exponent: exponent('KRW'),
                    currency: 'KRW',
                  )
                  : currencyLedger == null
                  ? ApproximateCurrencyDisplay.fromMajor(
                    originalAmount: expense.totalAmount,
                    originalCurrency: originalCurrency,
                    displayCurrency: 'KRW',
                    ratesBaseCurrency: dashboard.userBaseCurrency,
                    rates: dashboard.rates,
                  )
                  : ApproximateCurrencyDisplay.resolve(
                    originalAmountMinor: currencyLedger.originalAmountMinor,
                    originalExponent: exponent(originalCurrency),
                    originalCurrency: originalCurrency,
                    displayCurrency: 'KRW',
                    ratesBaseCurrency: dashboard.userBaseCurrency,
                    rates: dashboard.rates,
                  );
          final splitResult = calculateExpenseSplits(
            expense: expense,
            members: workspace.members,
          );
          final fx = expense.fxRate > 0 ? expense.fxRate : 1.0;
          final splits = {
            for (final entry in splitResult.splits.entries)
              entry.key: entry.value / fx,
          };

          return SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.horizontalPadding,
                    vertical: AppSpacing.s10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 상단 요약 카드
                      Container(
                        padding: AppSpacing.all20,
                        decoration: BoxDecoration(
                          color: AppColors.of(context).surface,
                          borderRadius: AppDecorations.borderXLarge,
                          border: Border.all(
                            color:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade100,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    expense.title,
                                    style: AppTextStyles.titleMedium.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.of(context).textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Gaps.h8,
                            ExpenseBadges(expense: expense, compact: false),
                            Gaps.h8,
                            Text(
                              '${expense.expenseDate.substring(0, 10)} · 결제인: ${_getMemberName(workspace.members, expense.paidBy)}',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.of(context).textSecondary,
                              ),
                            ),
                            Gaps.h20,
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.end,
                              spacing: AppSpacing.s12,
                              runSpacing: AppSpacing.s4,
                              children: [
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: metrics.paddedContentWidth,
                                  ),
                                  child: Text(
                                    currencyLedger == null
                                        ? CurrencyUtil.formatAmountWithCode(
                                          expense.totalAmount,
                                          expense.currency,
                                        )
                                        : formatMinorAmount(
                                          currencyLedger.originalAmountMinor,
                                          currencyLedger.originalCurrency,
                                          exponent(
                                            currencyLedger.originalCurrency,
                                          ),
                                        ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.titleLarge.copyWith(
                                      fontSize: metrics.isCompact ? 28 : 32,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.of(context).textPrimary,
                                    ),
                                  ),
                                ),
                                if (currencyLedgerLookupComplete &&
                                    currencyLedger == null &&
                                    expense.visibility ==
                                        ExpenseVisibility.trip)
                                  Text(
                                    '이전 기록 · 기준 금액 수동 검토 필요',
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: AppColors.of(context).warning,
                                    ),
                                  )
                                else if (originalCurrency != 'KRW')
                                  Text(
                                    approximateDisplay.label,
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color:
                                          approximateDisplay.isAvailable
                                              ? AppColors.of(
                                                context,
                                              ).textSecondary
                                              : AppColors.of(context).warning,
                                    ),
                                  ),
                              ],
                            ),
                            if (currencyLedger != null) ...[
                              Gaps.h8,
                              Text(
                                fxProvenanceLabel(currencyLedger.fx),
                                style: AppTextStyles.caption.copyWith(
                                  color:
                                      currencyLedger.fx.kind == FxKind.reference
                                          ? colors.textSecondary
                                          : colors.warning,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Gaps.h12,
                      Container(
                        padding: AppSpacing.all14,
                        decoration: BoxDecoration(
                          color:
                              expense.visibility == ExpenseVisibility.private
                                  ? colors.warningLight
                                  : colors.catBackground,
                          borderRadius: AppDecorations.borderLarge,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              expense.visibility == ExpenseVisibility.private
                                  ? Icons.lock_outline
                                  : Icons.group_outlined,
                              color:
                                  expense.visibility ==
                                          ExpenseVisibility.private
                                      ? colors.warning
                                      : colors.textSecondary,
                            ),
                            Gaps.w8,
                            Expanded(
                              child: Text(
                                expense.visibility == ExpenseVisibility.private
                                    ? '이 경비는 작성자만 볼 수 있습니다.'
                                    : '이 경비는 여행 멤버와 공유됩니다.',
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Gaps.h24,

                      // 지분 정산 매칭 피드 헤더
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.s8,
                        runSpacing: AppSpacing.s8,
                        children: [
                          Text(
                            isExpenseSettleable(expense)
                                ? '지분 정산 매칭 피드'
                                : '정산 제외 지출',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.of(context).textPrimary,
                            ),
                          ),
                          if (canUseLegacySplitEditor &&
                              isExpenseSettleable(expense) &&
                              expense.paymentType == 'personal')
                            TextButton.icon(
                              onPressed:
                                  () => detail.setEditingSplit(
                                    !detailState.isEditingSplit,
                                  ),
                              icon: Icon(
                                detailState.isEditingSplit
                                    ? Icons.close
                                    : Icons.edit,
                                size: 16,
                              ),
                              label: Text(
                                detailState.isEditingSplit
                                    ? '편집 취소'
                                    : '정산 인원/금액 세부 편집',
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.of(context).primary,
                                textStyle: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                      Gaps.h12,

                      if (canUseLegacySplitEditor && detailState.isEditingSplit)
                        ExpenseSplitEditor(
                          expense: expense,
                          workspace: workspace,
                          showHeader: false,
                          onSaved: () => detail.setEditingSplit(false),
                        ),

                      // 멤버별 정산 리스트
                      if (!detailState.isEditingSplit) ...[
                        if (!isExpenseSettleable(expense))
                          Container(
                            padding: AppSpacing.all20,
                            decoration: BoxDecoration(
                              color: AppColors.of(context).surface,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  expense.paymentType == 'common'
                                      ? Icons.paid_outlined
                                      : Icons.remove_circle_outline,
                                  color: AppColors.of(context).textSecondary,
                                ),
                                Gaps.h8,
                                Text(
                                  expense.paymentType == 'common'
                                      ? '이 지출은 공금 예산에서 차감되며, 추가 정산이 필요하지 않습니다.'
                                      : '이 지출은 정산에 포함되지 않습니다.',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 13,
                                    color: AppColors.of(context).textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (splits.isEmpty && canUseLegacySplitEditor)
                          Container(
                            padding: AppSpacing.all20,
                            decoration: BoxDecoration(
                              color: AppColors.of(context).surface,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  '아직 정산 배분이 설정되지 않았습니다.',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.of(context).textSecondary,
                                  ),
                                ),
                                Gaps.h12,
                                ElevatedButton(
                                  onPressed: () {
                                    context.pushExpenseSplit(
                                      tripId,
                                      expense.id,
                                    );
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        AppColors.of(context).primary,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: AppDecorations.borderMedium,
                                    ),
                                  ),
                                  child: Text('배분 설정하기'),
                                ),
                              ],
                            ),
                          )
                        else
                          ...workspace.members
                              .where((m) => splits.containsKey(m.id))
                              .map((member) {
                                final isMemberPayer =
                                    member.id == expense.paidBy;
                                final share = splits[member.id] ?? 0.0;
                                final settled =
                                    expense.settledSplits[member.id] ?? false;
                                final isExcluded = expense.excludedMembers
                                    .contains(member.id);
                                final canToggle =
                                    expense.paidBy == currentUserId ||
                                    member.id == currentUserId;

                                return ExpenseSplitMemberCard(
                                  member: member,
                                  expense: expense,
                                  share: share,
                                  settled: settled,
                                  isExcluded: isExcluded,
                                  isMemberPayer: isMemberPayer,
                                  isLoading: detailState.isSaving,
                                  canToggle: canToggle,
                                  onToggle:
                                      () => _toggleSettled(
                                        context,
                                        ref,
                                        workspace,
                                        expense,
                                        member.id,
                                        !settled,
                                      ),
                                );
                              }),
                      ],

                      Gaps.h24,

                      // 하단 버튼
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () => context.pop(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1E293B),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.s16,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: AppDecorations.borderLarge,
                            ),
                          ),
                          child: Text(
                            '경비 목록 전체 보기',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      Gaps.h24,
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _getMemberName(List<TripMember> members, String userId) {
    return members.where((m) => m.id == userId).firstOrNull?.name ??
        '알 수 없는 멤버';
  }
}
