import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../data/providers/currency_provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/settlement_helper.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_list_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expenses_settlement_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';

class TripExpensesTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripExpensesTab({super.key, required this.workspace});

  @override
  ConsumerState<TripExpensesTab> createState() => _TripExpensesTabState();
}

class _TripExpensesTabState extends ConsumerState<TripExpensesTab> {
  String? get _currentUserId => ref.read(currentUserProvider)?.id;
  TripMemberAccess get _memberAccess =>
      resolveTripMemberAccess(widget.workspace, _currentUserId);
  bool get _isViewer => _memberAccess.isViewer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(
            tripDashboardViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(widget.workspace);
    });
  }

  Future<void> _settleAllExpenses(ExpensesListViewModel controller) async {
    final unsplitExpenses = controller.outstandingExpenses(
      widget.workspace.expenses,
    );
    if (unsplitExpenses.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text('정산 완료 처리'),
            content: Text(
              '아직 정산되지 않은 경비 ${unsplitExpenses.length}건을 정산 완료로 처리하시겠습니까?\n실제 송금은 완료된 후 눌러주세요.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('취소'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('확인'),
              ),
            ],
          ),
    );
    if (confirm != true) return;

    final result = await controller.settleAll(widget.workspace.expenses);

    if (!mounted) return;
    result.when(
      success:
          (_) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('정산 완료 처리되었습니다.'))),
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('정산 처리 실패: $error'))),
    );
  }

  Widget _buildTabChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: AppSpacing.s8),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s14),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? AppColors.of(context).primary
                  : AppColors.of(context).catBackground,
          borderRadius: BorderRadius.circular(20),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color:
                isSelected ? Colors.white : AppColors.of(context).textSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final expenses = widget.workspace.expenses;
    final listState = ref.watch(
      expensesListViewModelProvider(widget.workspace.trip.id),
    );
    final list = ref.read(
      expensesListViewModelProvider(widget.workspace.trip.id).notifier,
    );
    final filteredExpenses = list.visibleExpenses(expenses);
    final outstandingCount = list.outstandingExpenses(expenses).length;
    final summaryAsync = ref.watch(
      tripCurrencySummaryProvider(widget.workspace.trip.id),
    );
    final ledgersAsync = ref.watch(
      tripCurrencyLedgersProvider(widget.workspace.trip.id),
    );
    final summary = currencyDataOrNull(summaryAsync);
    final ledgers = currencyDataOrNull(ledgersAsync);
    final currencyCatalog = currencyDataOrNull(
      ref.watch(currencyCatalogProvider),
    );
    final ledgerIds = ledgers?.map((ledger) => ledger.expenseId).toSet();
    final hasLegacyOrMissingShare =
        ledgers != null &&
        expenses.any(
          (expense) =>
              expense.visibility == ExpenseVisibility.trip &&
              (!ledgerIds!.contains(expense.id) ||
                  (isExpenseSettleable(expense) &&
                      expense.splitMembers.isEmpty)),
        );
    final settledCount =
        expenses
            .where(
              (expense) =>
                  isExpenseSettleable(expense) &&
                  expense.settlementStatus == 'settled',
            )
            .length;
    final displayedExpenses = filteredExpenses;
    final currencyComplete =
        summary?.isComplete == true &&
        ledgers != null &&
        !hasLegacyOrMissingShare;
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final userBaseCurrency = dashboardState.userBaseCurrency;
    final colors = AppColors.of(context);

    return Material(
      color: colors.background,
      child: Stack(
        children: [
          CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // 1. 상단 제어 바
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s20,
                    vertical: AppSpacing.s12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '경비 지출 내역',
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s24,
                    0,
                    AppSpacing.s24,
                    AppSpacing.s12,
                  ),
                  child: TripCurrencyPanel(workspace: widget.workspace),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    0,
                    AppSpacing.s16,
                    AppSpacing.s12,
                  ),
                  child: ExpensesSettlementCard(
                    workspace: widget.workspace,
                    currencyComplete: currencyComplete,
                    onSettleAll:
                        listState.isSettling
                            ? () {}
                            : () => _settleAllExpenses(list),
                  ),
                ),
              ),

              // 2. 정산 탭 필터 칩 바
              SliverToBoxAdapter(
                child: Container(
                  height: 48,
                  margin: const EdgeInsets.only(bottom: AppSpacing.s8),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s8,
                    ),
                    children: [
                      _buildTabChip(
                        label: '전체 (${expenses.length})',
                        isSelected: listState.filter == ExpensesListFilter.all,
                        onTap: () => list.selectFilter(ExpensesListFilter.all),
                      ),
                      _buildTabChip(
                        label: '정산 전 ($outstandingCount)',
                        isSelected:
                            listState.filter == ExpensesListFilter.outstanding,
                        onTap:
                            () => list.selectFilter(
                              ExpensesListFilter.outstanding,
                            ),
                      ),
                      _buildTabChip(
                        label: '정산 완료 ($settledCount)',
                        isSelected:
                            listState.filter == ExpensesListFilter.settled,
                        onTap:
                            () => list.selectFilter(ExpensesListFilter.settled),
                      ),
                    ],
                  ),
                ),
              ),

              // 4. 경비 지출 리스트 영역
              displayedExpenses.isEmpty
                  ? SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.receipt_long,
                            size: 48,
                            color: Colors.grey,
                          ),
                          Gaps.h12,
                          Text(
                            listState.filter == ExpensesListFilter.outstanding
                                ? '정산 전 경비가 없습니다.'
                                : listState.filter == ExpensesListFilter.settled
                                ? '정산 완료된 경비가 없습니다.'
                                : '등록된 지출 내역이 없습니다.',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: AppColors.of(context).textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  : SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.s16,
                      AppSpacing.s8,
                      AppSpacing.s16,
                      0,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final expense = displayedExpenses[index];
                        return ExpenseItemCard(
                          expense: expense,
                          workspace: widget.workspace,
                          userBaseCurrency: userBaseCurrency,
                          rates: dashboardState.rates,
                          currencyLedger:
                              ledgers
                                  ?.where(
                                    (ledger) => ledger.expenseId == expense.id,
                                  )
                                  .firstOrNull,
                          currencyLedgerLookupComplete: ledgers != null,
                          currencyCatalog: currencyCatalog,
                        );
                      }, childCount: displayedExpenses.length),
                    ),
                  ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).bottom + AppSpacing.s12,
                ),
              ),
            ],
          ),
          if (!_isViewer)
            Positioned(
              right: AppSpacing.s16,
              bottom: AppSpacing.s24 + MediaQuery.paddingOf(context).bottom,
              child: FloatingActionButton(
                heroTag: 'expenses_fab_${widget.workspace.trip.id}',
                onPressed: () {
                  GoRouter.of(
                    context,
                  ).push('/trips/${widget.workspace.trip.id}/expense/add');
                },
                backgroundColor: colors.primary,
                child: const Icon(Icons.add, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }
}

// getAvatarUrl helper imported from avatar_helper.dart
