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
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_detail_viewmodel.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_badges.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_member_card.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_not_found_state.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_save_feedback.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_memo.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class ExpenseDetailScreen extends ConsumerStatefulWidget {
  final String tripId;
  final String expenseId;

  const ExpenseDetailScreen({
    super.key,
    required this.tripId,
    required this.expenseId,
    this.confirm = false,
  });

  /// 예전 마감을 확인하러 왔다. 그 자리를 보여 주고 마치면 돌아간다.
  final bool confirm;

  @override
  ConsumerState<ExpenseDetailScreen> createState() =>
      _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends ConsumerState<ExpenseDetailScreen> {
  String get tripId => widget.tripId;
  String get expenseId => widget.expenseId;
  final _confirmSpot = GlobalKey();
  bool _shownConfirm = false;

  /// 정산 화면에서 왔으면 확인하는 자리가 그려진 뒤 그곳까지 내려간다.
  void _showConfirm() {
    if (!widget.confirm || _shownConfirm) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final spot = _confirmSpot.currentContext;
      if (spot == null || _shownConfirm) return;
      _shownConfirm = true;
      Scrollable.ensureVisible(spot, alignment: .5);
    });
  }

  late final bool _connected;
  late final WorkspaceViewerIdentity? _viewer;
  @override
  void initState() {
    super.initState();
    _connected = ref.read(expenseBackendProvider);
    _viewer = ref.read(currentWorkspaceViewerProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_connected &&
          mounted &&
          _viewer == ref.read(currentWorkspaceViewerProvider)) {
        ensureExpenseData(ref, tripId);
      }
    });
  }

  Future<void> _act(
    ExpenseAccess access,
    Future<ExpenseSave> Function() write,
    String success, {
    bool close = false,
    String? refused,
  }) async {
    if (!mounted ||
        _viewer != ref.read(currentWorkspaceViewerProvider) ||
        !access.read.current) {
      return;
    }
    var message = success;
    try {
      final result = await write();
      if (result == ExpenseSave.savedButRefreshFailed) return;
    } on ExpenseWriteError catch (error) {
      message =
          error == ExpenseWriteError.denied
              ? refused ?? error.message
              : error.message;
      close = false;
    }
    if (!mounted ||
        _viewer != ref.read(currentWorkspaceViewerProvider) ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    if (close) context.pop();
  }

  Color _deleteTextColor(BuildContext context) {
    final colors = context.colors;
    return Color.alphaBlend(
      colors.textPrimary.withValues(alpha: 0.2),
      colors.danger,
    );
  }

  Future<void> _deleteExpense(
    ExpenseAccess access,
    ExpenseDetailViewModel detail,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text('경비 내역 삭제'),
            content: Text('이 경비 기록을 삭제할까요?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('취소'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: _deleteTextColor(context),
                ).withPressMark(context),
                onPressed: () => Navigator.pop(context, true),
                child: Text('삭제'),
              ),
            ],
          ),
    );

    if (confirm == true && mounted) {
      final row = access.read.byExpenseId[widget.expenseId];
      final questions = row == null ? const [] : access.read.questions(row);
      await _act(
        access,
        () => detail.deleteExpense(access),
        '경비를 삭제했어요.',
        close: true,
        // 어느 경비에 계정을 지운 사람이 있었는지는 서버가 따로 말해 주지 않는다.
        refused:
            questions.isNotEmpty &&
                    questions.every(ExpenseAccess.unfitReasons.contains)
                ? '서버가 지우지 않았어요. 계정을 지운 멤버가 있던 경비는 지울 수 없어요.'
                : null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_viewer != ref.watch(currentWorkspaceViewerProvider)) {
      return const Scaffold(body: ExpenseNotFoundState());
    }
    _showConfirm();
    final workspaceState = ref.watch(currentUserTripWorkspaceProvider(tripId));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final warningText = context.expenseLabel(colors.warning);
    final visibilityText = context.expenseLabel(colors.textSecondary);
    final metrics = AdaptiveLayout.of(context);
    final access = _connected ? ref.watch(expenseAccessProvider(tripId)) : null;
    final row = access?.read.byExpenseId[expenseId];
    final kept =
        row != null &&
        row.legacyClosed &&
        row.batchId == null &&
        ref.watch(keptClosureProvider(row)).asData?.value == true;
    final canEdit = row != null && access!.canEdit(row);
    final canDelete = row != null && access!.canDelete(row);
    final canReview = row != null && access!.canReviewLedger(row);
    final detailKey = ExpenseDetailKey(tripId: tripId, expenseId: expenseId);
    final detailState = ref.watch(expenseDetailViewModelProvider(detailKey));
    final detail = ref.read(expenseDetailViewModelProvider(detailKey).notifier);
    final catalog =
        access?.read.catalog.values ??
        (_connected
            ? null
            : currencyDataOrNull(ref.watch(currencyCatalogProvider))) ??
        const <CurrencyCatalogEntry>[];
    final ledgers =
        _connected
            ? null
            : currencyDataOrNull(
              ref.watch(tripCurrencyLedgersProvider(tripId)),
            );
    final currencyLedgerLookupComplete =
        _connected ? row != null : ledgers != null;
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
          if (canEdit || canReview)
            TextButton(
              onPressed:
                  detailState.isSaving
                      ? null
                      : () => context.pushExpenseEdit(tripId, expenseId),
              child: Text(
                '수정',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: context.primaryTint.text,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (canDelete)
            TextButton(
              onPressed:
                  detailState.isSaving
                      ? null
                      : () => _deleteExpense(access, detail),
              child: Text(
                '삭제',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.bold,
                  color: _deleteTextColor(context),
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
                  () =>
                      ref
                          .read(
                            currentUserTripWorkspaceProvider(tripId).notifier,
                          )
                          .retryFailedReads(),
            ),
        success: (workspace) {
          if (_connected && access == null) return ExpenseReadRecovery(tripId);
          final expense =
              _connected
                  ? row?.expense
                  : workspace.expenses
                      .where((e) => e.id == expenseId)
                      .firstOrNull;
          if (expense == null) {
            if (access != null && !access.read.complete) {
              return ExpenseReadRecovery(tripId);
            }
            return const ExpenseNotFoundState();
          }

          final currencyLedger =
              row?.ledger ??
              ledgers
                  ?.where((ledger) => ledger.expenseId == expense.id)
                  .firstOrNull;
          final canUseLegacySplitEditor =
              currencyLedgerLookupComplete &&
              currencyLedger == null &&
              (!_connected || canEdit);
          int? catalogExponent(String currency) =>
              catalog
                  .where((entry) => entry.code == currency)
                  .firstOrNull
                  ?.exponent;
          final originalCurrency =
              currencyLedger?.originalCurrency ?? expense.currency;
          final exponent = catalogExponent(originalCurrency);
          final settleable = row?.isShared ?? isExpenseSettleable(expense);
          final names = SettlementMemberLabels.of(workspace);
          final approximateDisplay =
              currencyLedger?.baseCurrency == 'KRW'
                  ? ApproximateCurrencyDisplay.fromWonSnapshot(
                    originalAmountMinor: currencyLedger!.originalAmountMinor,
                    originalExponent: catalogExponent(originalCurrency),
                    fx: currencyLedger.fx,
                  )
                  : currencyLedger == null &&
                      _connected &&
                      expense.visibility == ExpenseVisibility.private
                  ? ApproximateCurrencyDisplay.fromPrivatePurchase(
                    expense,
                    access?.read,
                  )
                  : currencyLedger == null
                  ? ApproximateCurrencyDisplay.fromMajor(
                    originalAmount: expense.totalAmount,
                    originalCurrency: originalCurrency,
                    displayCurrency: 'KRW',
                    ratesBaseCurrency: dashboard.userBaseCurrency,
                    rates: dashboard.rates,
                  )
                  : exponent == null
                  ? null
                  : ApproximateCurrencyDisplay.resolve(
                    originalAmountMinor: currencyLedger.originalAmountMinor,
                    originalExponent: exponent,
                    originalCurrency: originalCurrency,
                    displayCurrency: 'KRW',
                    ratesBaseCurrency: dashboard.userBaseCurrency,
                    rates: dashboard.rates,
                  );
          final canAllocate =
              canEdit &&
              row.isShared &&
              row.ledger != null &&
              row.reasons.isEmpty;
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
                            ExpenseBadges(
                              expense: expense,
                              compact: false,
                              row: row,
                            ),
                            Gaps.h8,
                            Text(
                              '${expense.expenseDate.split('T').first} · 결제인: ${names.label(expense.paidBy, fallback: '알 수 없는 멤버')}',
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
                                          exponent: exponent,
                                        )
                                        : exponent == null
                                        ? '원금 통화 단위 확인 필요'
                                        : formatMinorAmount(
                                          currencyLedger.originalAmountMinor,
                                          currencyLedger.originalCurrency,
                                          exponent,
                                        ),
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
                                      color: warningText,
                                    ),
                                  )
                                else if (originalCurrency != 'KRW')
                                  Text(
                                    approximateDisplay?.label ?? 'KRW 환산 정보 없음',
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color:
                                          approximateDisplay?.isAvailable ==
                                                  true
                                              ? colors.textSecondary
                                              : warningText,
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
                                          : warningText,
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
                                      ? warningText
                                      : visibilityText,
                            ),
                            Gaps.w8,
                            Expanded(
                              child: Text(
                                expense.visibility == ExpenseVisibility.private
                                    ? '이 경비는 작성자만 볼 수 있어요.'
                                    : '이 경비는 여행 멤버와 공유돼요.',
                                style: AppTextStyles.caption.copyWith(
                                  color: visibilityText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Gaps.h24,

                      if (expenseNote(expense).isNotEmpty) ...[
                        Text(expenseNote(expense)),
                        Gaps.h16,
                      ],
                      // 지분 정산 매칭 피드 헤더
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.s8,
                        runSpacing: AppSpacing.s8,
                        children: [
                          Text(
                            settleable ? '멤버별 정산 내역' : '정산 제외 지출',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.of(context).textPrimary,
                            ),
                          ),
                          if (canUseLegacySplitEditor &&
                              settleable &&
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
                                foregroundColor: context.primaryTint.text,
                                textStyle: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ).withPressMark(context),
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
                      if (!canUseLegacySplitEditor ||
                          !detailState.isEditingSplit) ...[
                        if (!settleable)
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
                                      ? '이 지출은 공금 예산에서 차감되며, 추가 정산이 필요하지 않아요.'
                                      : '이 지출은 정산에 포함되지 않아요.',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 13,
                                    color: AppColors.of(context).textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (row != null && access != null) ...[
                          if (!kept)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.s8,
                              ),
                              child: Text(
                                expenseSettlementLabel(row, access.read),
                                style: AppTextStyles.caption,
                              ),
                            ),
                          if ((kept ||
                                  row.settlementKind ==
                                      SettlementKind.review) &&
                              access.canReviewClosure(row, kept: kept)) ...[
                            Text(
                              key: _confirmSpot,
                              kept
                                  ? '기존 마감 유지 · 직접 수납 아님'
                                  : '기존 마감 확인 필요 · 직접 수납과 구분돼요.',
                            ),
                            for (final reopen in [if (!kept) false, true])
                              OutlinedButton(
                                onPressed:
                                    detailState.isSaving
                                        ? null
                                        : () => _act(
                                          access,
                                          () => detail.reviewClosure(
                                            access,
                                            reopen: reopen,
                                          ),
                                          '마감 검토를 저장했어요.',
                                          close: widget.confirm,
                                        ),
                                child: Text(
                                  reopen ? '미수납으로 다시 열기' : '기존 마감 유지',
                                ),
                              ),
                          ],
                          for (final share in row.shares)
                            ExpenseSplitMemberCard.record(
                              member: access.members[share.userId],
                              displayName: names.label(
                                share.userId,
                                fallback: '알 수 없는 멤버',
                              ),
                              expense: expense,
                              isMemberPayer: share.userId == expense.paidBy,
                              settled: share.isSettled,
                              isLoading: detailState.isSaving,
                              storedAmount:
                                  share.amountMinor == null
                                      ? '나눈 금액 확인 필요'
                                      : formatMinorAmount(
                                        share.amountMinor!,
                                        access.read.snapshot.baseCurrency,
                                        access.read.snapshot.exponent!,
                                      ),
                              receiptStatus: _receiptStatus(
                                access.read,
                                row,
                                share,
                              ),
                              onToggle:
                                  access.canConfirmDirectReceipt(
                                        row,
                                        share.userId,
                                        !share.isSettled,
                                      )
                                      ? () => _act(
                                        access,
                                        () => detail.toggleSettlement(
                                          access,
                                          share.userId,
                                          !share.isSettled,
                                        ),
                                        share.isSettled
                                            ? '수납 확인 취소'
                                            : '수납 확인 완료',
                                      )
                                      : null,
                            ),
                          if (canAllocate)
                            ExpansionTile(
                              title: const Text('기준 통화 분담 변경'),
                              children: [
                                LedgerAllocationEditor(
                                  key: ObjectKey(row),
                                  expense: expense,
                                  access: access,
                                ),
                              ],
                            ),
                        ],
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
                          ).withPressMark(context),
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

  String _receiptStatus(
    SettlementRead read,
    SettlementExpenseRow row,
    SettlementShare share,
  ) {
    if (read.questions(row).isNotEmpty) return '정산 상태 확인 필요';
    if (share.userId == row.expense.paidBy) return '결제인 본인 몫';
    final batch = row.settlementKind == SettlementKind.batch;
    // A batch locks the expense but only freezes its outstanding shares.
    if ((!batch || row.batchId != null && !row.legacyClosed) &&
        share.isSettled &&
        share.settledAt != null &&
        share.amountMinor != null &&
        share.amountMinor! > BigInt.zero) {
      return '직접 수납 완료';
    }
    return batch ? '건별 수납 아님' : '저장된 몫';
  }
}
