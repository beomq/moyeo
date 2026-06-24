import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expenses_settlement_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';

class TripExpensesTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripExpensesTab({super.key, required this.workspace});

  @override
  ConsumerState<TripExpensesTab> createState() => _TripExpensesTabState();
}

class _TripExpensesTabState extends ConsumerState<TripExpensesTab> {
  String _activeTab = 'all'; // 'all', 'unsplit', 'settled'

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

  Future<void> _settleAllExpenses() async {
    final unsplitExpenses =
        widget.workspace.expenses
            .where(
              (e) =>
                  !e.isDeposit &&
                  (e.settlementStatus ?? 'unsplit') != 'settled',
            )
            .toList();
    if (unsplitExpenses.isEmpty) return;

    try {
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

      final expenseIds = unsplitExpenses.map((e) => e.id).toList();

      final result = await ref
          .read(expensesViewModelProvider(widget.workspace.trip.id).notifier)
          .settleAllExpenses(expenseIds: expenseIds);

      result.when(
        success: (_) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('정산 완료 처리되었습니다.')));
          }
        },
        failure: (e) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('정산 처리 실패: $e')));
          }
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('정산 처리 실패: $e')));
      }
    }
  }

  Widget _buildTabChip(String tabValue, String label) {
    final isSelected = _activeTab == tabValue;
    return GestureDetector(
      onTap: () {
        setState(() {
          _activeTab = tabValue;
        });
      },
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

    // 탭 필터링 적용된 경비 목록
    final filteredExpenses =
        expenses.where((exp) {
          if (_activeTab == 'all') return true;
          final status = exp.settlementStatus ?? 'unsplit';
          return status == _activeTab;
        }).toList();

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

              // 1.5 프리미엄 실시간 정산 현황판 카드 (별도 위젯으로 추출)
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
                    onSettleAll: _settleAllExpenses,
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
                      _buildTabChip('all', '전체 (${expenses.length})'),
                      _buildTabChip(
                        'unsplit',
                        '정산 전 (${expenses.where((e) => !e.isDeposit && (e.settlementStatus ?? 'unsplit') != 'settled').length})',
                      ),
                      _buildTabChip(
                        'settled',
                        '정산 완료 (${expenses.where((e) => e.settlementStatus == 'settled').length})',
                      ),
                    ],
                  ),
                ),
              ),

              // 4. 경비 지출 리스트 영역
              filteredExpenses.isEmpty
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
                            _activeTab == 'unsplit'
                                ? '정산 전 경비가 없습니다.'
                                : _activeTab == 'settled'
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
                        final expense = filteredExpenses[index];
                        return ExpenseItemCard(
                          expense: expense,
                          workspace: widget.workspace,
                          userBaseCurrency: userBaseCurrency,
                          rates: dashboardState.rates,
                        );
                      }, childCount: filteredExpenses.length),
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
