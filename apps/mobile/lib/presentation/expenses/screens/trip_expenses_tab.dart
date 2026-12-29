import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../data/providers/currency_provider.dart';
import '../../../../data/providers/expense_mutation_provider.dart';
import '../../../../data/providers/settlement_provider.dart';
import '../../../../data/repositories/settlement_repository.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../workspace/viewmodels/trip_workspace_viewmodel.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/settlement_helper.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_list_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expenses_settlement_card.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_batch_sheet.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/core/theme/press_mark.dart';

// Revoke the subscription synchronously with the old shell's identity. A
// widget is unmounted only after providers scheduled this frame have flushed.
final _visitedExpenses = Provider.autoDispose
    .family<AsyncValue<SettlementRead>, (String, WorkspaceViewerIdentity?)>((
      ref,
      key,
    ) {
      final (tripId, viewer) = key;
      if (viewer == null ||
          ref.watch(currentWorkspaceViewerProvider) != viewer ||
          ref.watch(currentUserProvider)?.id != viewer.userId) {
        return const AsyncLoading();
      }
      return ref.watch(settlementProvider(tripId));
    });

/// Keep the reader subscribed while another tab is visible. The first page
/// is sufficient for browsing, but not for filtering the whole trip.
class WorkspaceExpenses extends ConsumerWidget {
  const WorkspaceExpenses({super.key, required this.workspace});
  final TripWorkspace workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = workspace.trip.id;
    final status = ref.watch(workspaceReadStatusProvider(id));
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    final result = ref.watch(_visitedExpenses((id, viewer)));
    final read = result.asData?.value;
    final filter = ref.watch(expensesListViewModelProvider(id)).filter;
    final workspaceVm = ref.read(currentUserTripWorkspaceProvider(id).notifier);
    if (status.failed.contains(WorkspaceSection.expenses) ||
        result.hasError ||
        (read != null && !read.current)) {
      return Center(
        child: TextButton(
          onPressed: () {
            if (status.failed.contains(WorkspaceSection.expenses)) {
              workspaceVm.retryFailedReads();
            } else {
              ref.read(settlementProvider(id).notifier).retry();
            }
          },
          child: Text(
            status.savedButRefreshFailed
                ? '저장 완료 · 경비 다시 조회'
                : '경비를 불러오지 못했어요. 다시 시도',
          ),
        ),
      );
    }
    if (read == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: () => workspaceVm.refreshSections({WorkspaceSection.expenses}),
      child: TripExpensesTab(
        key: PageStorageKey((id, filter)),
        workspace: workspace,
        read: read,
      ),
    );
  }
}

class TripExpensesTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;
  final SettlementRead? read;

  const TripExpensesTab({super.key, required this.workspace, this.read});

  @override
  ConsumerState<TripExpensesTab> createState() => _TripExpensesTabState();
}

class _TripExpensesTabState extends ConsumerState<TripExpensesTab> {
  TripWorkspace? _memberScope;
  Set<String> _editors = const {};
  bool _openingSheet = false;
  bool _openingExpense = false;

  Future<void> _showBatch() async {
    if (_openingSheet || widget.read?.current != true) return;
    _openingSheet = true;
    try {
      await showSettlementBatchSheet(context, tripId: widget.workspace.trip.id);
    } finally {
      _openingSheet = false;
    }
  }

  void _selectFilter(ExpensesListFilter filter) {
    final id = widget.workspace.trip.id;
    ref.read(expensesListViewModelProvider(id).notifier).selectFilter(filter);
    if (filter != ExpensesListFilter.all && widget.read?.complete == false) {
      ref.read(currentUserTripWorkspaceProvider(id).notifier).ensureSections({
        WorkspaceSection.expenses,
      });
    }
  }

  Widget _buildTabChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.s8),
      child: PressInk(
        onTap: onTap,
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? AppColors.of(context).primary
                  : AppColors.of(context).catBackground,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s14),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              color:
                  isSelected
                      ? Colors.white
                      : AppColors.of(context).textSecondary,
            ),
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
    final read = widget.read;
    final groups = read == null ? null : groupsFor(read);
    final filteredExpenses =
        groups?.visible(listState.filter) ?? list.visibleExpenses(expenses);
    final outstandingCount =
        groups?.outstanding.length ?? list.outstandingExpenses(expenses).length;
    final complete = read?.complete ?? true;
    final currencyCatalog =
        read?.catalog.values.toList(growable: false) ??
        currencyDataOrNull(ref.watch(currencyCatalogProvider));
    final settledCount =
        groups?.settled.length ??
        expenses
            .where(
              (expense) =>
                  isExpenseSettleable(expense) &&
                  expense.settlementStatus == 'settled',
            )
            .length;
    final displayedExpenses = filteredExpenses;
    final currencyComplete = read != null && read.current;
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final userBaseCurrency = dashboardState.userBaseCurrency;
    final colors = AppColors.of(context);
    if (!identical(_memberScope, widget.workspace)) {
      _memberScope = widget.workspace;
      _editors = {
        for (final m in widget.workspace.members)
          if (m.status == 'accepted' &&
              (m.role == 'owner' || m.role == 'editor'))
            m.id,
      };
    }
    final id = widget.workspace.trip.id;
    final actor = ref.watch(currentUserProvider)?.id;
    final status =
        read == null ? null : ref.watch(workspaceReadStatusProvider(id));
    final viewer =
        read == null ? null : ref.watch(currentWorkspaceViewerProvider);
    if (read != null &&
        (!read.current || viewer == null || viewer.userId != actor)) {
      return const Center(child: CircularProgressIndicator());
    }
    // Membership/status and the leased read already rebuild this tab. Do
    // not subscribe rows to an unkeyed reader that outlives this viewer.
    final grant =
        read != null && status!.canWrite(WorkspaceSection.expenses)
            ? ref.read(expenseAccessProvider(id))
            : null;
    final rowAccess =
        grant != null && grant.viewer == viewer && identical(grant.read, read)
            ? grant
            : null;
    final addVisible =
        read != null &&
        read.current &&
        _editors.contains(actor) &&
        status!.canWrite(WorkspaceSection.members);
    return Material(
      color: colors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRect(
              child: CustomScrollView(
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

                  if (read == null || read.drafts.isNotEmpty)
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
                        read: read,
                        onOpen: _showBatch,
                      ),
                    ),
                  ),

                  // 2. 정산 탭 필터 칩 바
                  SliverToBoxAdapter(
                    child: Container(
                      height: 32 + MediaQuery.textScalerOf(context).scale(16),
                      margin: const EdgeInsets.only(bottom: AppSpacing.s8),
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s16,
                          vertical: AppSpacing.s2,
                        ),
                        children: [
                          _buildTabChip(
                            label:
                                '전체 (${read?.snapshot.visibleCount ?? expenses.length})',
                            isSelected:
                                listState.filter == ExpensesListFilter.all,
                            onTap:
                                () => list.selectFilter(ExpensesListFilter.all),
                          ),
                          _buildTabChip(
                            label:
                                complete ? '정산 전 ($outstandingCount)' : '정산 전',
                            isSelected:
                                listState.filter ==
                                ExpensesListFilter.outstanding,
                            onTap:
                                () => _selectFilter(
                                  ExpensesListFilter.outstanding,
                                ),
                          ),
                          _buildTabChip(
                            label: complete ? '정산 완료 ($settledCount)' : '정산 완료',
                            isSelected:
                                listState.filter == ExpensesListFilter.settled,
                            onTap:
                                () => _selectFilter(ExpensesListFilter.settled),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // 4. 경비 지출 리스트 영역
                  !complete && listState.filter != ExpensesListFilter.all
                      ? SliverToBoxAdapter(
                        child: TextButton(
                          onPressed:
                              () => ref
                                  .read(
                                    currentUserTripWorkspaceProvider(
                                      widget.workspace.trip.id,
                                    ).notifier,
                                  )
                                  .refreshSections({WorkspaceSection.expenses}),
                          child: const Text('전체 경비 다시 조회'),
                        ),
                      )
                      : displayedExpenses.isEmpty
                      ? SliverFillRemaining(
                        hasScrollBody: false,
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
                                listState.filter ==
                                        ExpensesListFilter.outstanding
                                    ? '정산 전 경비가 없습니다.'
                                    : listState.filter ==
                                        ExpensesListFilter.settled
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
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final expense = displayedExpenses[index];
                            return ExpenseItemCard(
                              expense: expense,
                              workspace: widget.workspace,
                              read: read,
                              access: rowAccess,
                              userBaseCurrency: userBaseCurrency,
                              rates: dashboardState.rates,
                              currencyLedger:
                                  read?.byExpenseId[expense.id]?.ledger,
                              currencyLedgerLookupComplete:
                                  read?.byExpenseId.containsKey(expense.id) ==
                                  true,
                              currencyCatalog: currencyCatalog,
                            );
                          }, childCount: displayedExpenses.length),
                        ),
                      ),
                  if (!complete)
                    SliverToBoxAdapter(
                      child: TextButton(
                        onPressed:
                            () =>
                                ref
                                    .read(
                                      settlementProvider(
                                        widget.workspace.trip.id,
                                      ).notifier,
                                    )
                                    .nextPage(),
                        child: const Text('경비 더 보기'),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height:
                          (addVisible
                              ? 0
                              : MediaQuery.paddingOf(context).bottom) +
                          AppSpacing.s12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (addVisible)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s16,
                  AppSpacing.s8,
                  AppSpacing.s16,
                  AppSpacing.s16,
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: StrongPressMark(
                    child: FloatingActionButton(
                      tooltip: '경비 추가',
                      heroTag: 'expenses_fab_$id',
                      onPressed: () async {
                        if (_openingExpense || !read.current) return;
                        final viewer = ref.read(currentWorkspaceViewerProvider);
                        if (viewer == null || viewer.userId != actor) return;
                        _openingExpense = true;
                        try {
                          // The form obtains its write grant after navigation.
                          if (ref.read(currentUserProvider)?.id != actor ||
                              !ref
                                  .read(workspaceReadStatusProvider(id))
                                  .canWrite(WorkspaceSection.members)) {
                            return;
                          }
                          await GoRouter.of(
                            context,
                          ).push<void>('/trips/$id/expense/add');
                        } finally {
                          _openingExpense = false;
                        }
                      },
                      backgroundColor: colors.primary,
                      child: const Icon(Icons.add, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// getAvatarUrl helper imported from avatar_helper.dart
