import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/settlement_helper.dart';
import '../../../../core/util/avatar_helper.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_member_access.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import '../../../../core/util/currency_util.dart';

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
              title: const Text('정산 완료 처리'),
              content: Text(
                '아직 정산되지 않은 경비 ${unsplitExpenses.length}건을 정산 완료로 처리하시겠습니까?\n실제 송금은 완료된 후 눌러주세요.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('취소'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('확인'),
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

  String _getMemberName(String userId) {
    final member =
        widget.workspace.members.where((m) => m.id == userId).firstOrNull;
    return member?.name ?? '알 수 없는 멤버';
  }

  String _currencySymbol(String currency) {
    return currency == "JPY"
        ? "¥"
        : currency == "USD"
        ? "\$"
        : "₩";
  }

  String _paymentTypeLabel(Expense expense) {
    if (expense.paymentType == 'common') return '공금';
    if (expense.paymentType == 'private') return '나만 보기';
    return '개인돈 정산';
  }

  void _showSplitEditor(Expense expense) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                              margin: const EdgeInsets.only(bottom: 16),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade300,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                '정산 세부 세팅',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.close,
                                  color: AppColors.textSecondary,
                                ),
                                onPressed: () => Navigator.pop(context),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          ExpenseSplitEditor(
                            expense: expense,
                            workspace: widget.workspace,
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

  Widget _buildMemberAvatar(TripMember member, {double radius = 14}) {
    final url = member.avatarUrl != null ? getAvatarUrl(member.avatarUrl!) : '';
    final fallback = member.name.isNotEmpty ? member.name.substring(0, 1) : 'M';
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.primary.withAlpha(30),
      backgroundImage: url.isNotEmpty ? NetworkImage(url) : null,
      child:
          url.isEmpty
              ? Text(
                fallback,
                style: TextStyle(
                  fontSize: radius * 0.65,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              )
              : null,
    );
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
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? AppColors.primary
                  : AppColors.of(context).catBackground,
          borderRadius: BorderRadius.circular(20),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final expenses = widget.workspace.expenses;
    final baseCurrency = widget.workspace.trip.baseCurrency;

    final balances = summarizeBalances(expenses, widget.workspace.members);
    final transfers = buildSettlementTransfers(balances);

    // 탭 필터링 적용된 경비 목록
    final filteredExpenses =
        expenses.where((exp) {
          if (_activeTab == 'all') return true;
          final status = exp.settlementStatus ?? 'unsplit';
          return status == _activeTab;
        }).toList();

    // 1. 실시간 환율 및 순 정산 수지 계산
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final userBaseCurrency = dashboardState.userBaseCurrency;

    final colors = AppColors.of(context);
    double myReceiveTotal = 0.0;
    double mySendTotal = 0.0;
    final myTransfers = <SettlementTransfer>[];

    for (final t in transfers) {
      if (t.toUserId == _currentUserId) {
        myReceiveTotal += t.amount;
        myTransfers.add(t);
      } else if (t.fromUserId == _currentUserId) {
        mySendTotal += t.amount;
        myTransfers.add(t);
      }
    }

    final myNetBalance = myReceiveTotal - mySendTotal;
    final myProfile = widget.workspace.members.firstWhere(
      (m) => m.id == _currentUserId,
      orElse:
          () => TripMember(
            id: '',
            name: '여행자',
            role: 'viewer',
            status: 'accepted',
          ),
    );

    // 사용자 기준 통화 환산 스트링 구성 (정산 순수지). 환율 없거나 기준통화와 동일하면 생략.
    String krwEquivalentStr = "";
    if (baseCurrency != userBaseCurrency && dashboardState.rates != null) {
      final convertedAmount = CurrencyUtil.convertToBase(
        amount: myNetBalance.abs(),
        fromCurrency: baseCurrency,
        base: userBaseCurrency,
        rates: dashboardState.rates,
      );
      krwEquivalentStr =
          "≈ ${CurrencyUtil.formatAmount(convertedAmount, userBaseCurrency)}";
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D0D0F) : colors.background,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // 1. 상단 제어 바
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '경비 지출 내역',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 1.5 프리미엄 실시간 정산 현황판 카드 (파란색 그라데이션)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.blue.withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${myProfile.name}님의 실시간 정산 현황',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            '실시간 환율 적용됨',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          myNetBalance > 0
                              ? '받을 금액: ${_currencySymbol(baseCurrency)} ${myNetBalance.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]},')}'
                              : myNetBalance < 0
                              ? '보낼 금액: ${_currencySymbol(baseCurrency)} ${(-myNetBalance).toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]},')}'
                              : '정산할 내역이 없습니다',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (krwEquivalentStr.isNotEmpty &&
                            myNetBalance != 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            krwEquivalentStr,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (myTransfers.isNotEmpty) ...[
                      Divider(
                        color: Colors.white.withValues(alpha: 0.15),
                        height: 24,
                      ),
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: myTransfers.length,
                        separatorBuilder:
                            (context, index) => Divider(
                              color: Colors.white.withValues(alpha: 0.08),
                              height: 12,
                            ),
                        itemBuilder: (context, index) {
                          final t = myTransfers[index];
                          final isMeReceiver = t.toUserId == _currentUserId;
                          final otherMemberName = _getMemberName(
                            isMeReceiver ? t.fromUserId : t.toUserId,
                          );

                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isMeReceiver
                                    ? 'From. $otherMemberName (받기)'
                                    : 'To. $otherMemberName (보내기)',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                CurrencyUtil.formatAmount(
                                  t.amount,
                                  baseCurrency,
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                    // 정산 묶어 정산하기 버튼 배치
                    if (!_isViewer &&
                        expenses.any(
                          (e) =>
                              !e.isDeposit &&
                              (e.settlementStatus ?? 'unsplit') != 'settled',
                        )) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _settleAllExpenses,
                          icon: const Icon(
                            Icons.receipt_long_outlined,
                            size: 14,
                            color: AppColors.primary,
                          ),
                          label: const Text(
                            '정산 완료 처리',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: AppColors.primary,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                isDark ? const Color(0xFF161619) : Colors.white,
                            foregroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // 2. 정산 탭 필터 칩 바
          SliverToBoxAdapter(
            child: Container(
              height: 48,
              margin: const EdgeInsets.only(bottom: 8),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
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
                      const SizedBox(height: 12),
                      Text(
                        _activeTab == 'unsplit'
                            ? '정산 전 경비가 없습니다.'
                            : _activeTab == 'settled'
                            ? '정산 완료된 경비가 없습니다.'
                            : '등록된 지출 내역이 없습니다.',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              : SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final expense = filteredExpenses[index];
                    final status = expense.settlementStatus ?? 'unsplit';

                    final splitResult = calculateExpenseSplits(
                      expense: expense,
                      members: widget.workspace.members,
                    );
                    final splitMemberIds = splitResult.splits.keys.toList();

                    return GestureDetector(
                      onTap: () {
                        context.push(
                          '/trips/${widget.workspace.trip.id}/expense/${expense.id}',
                        );
                      },
                      child: Card(
                        elevation: 0,
                        color: isDark ? const Color(0xFF161619) : Colors.white,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color:
                                isDark
                                    ? const Color(0xFF1E1E24)
                                    : Colors.grey.shade100,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // 제목 + 뱃지 | 원래 통화 금액
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                expense.title,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.bold,
                                                  color: colors.textPrimary,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color:
                                                    status == 'settled'
                                                        ? Colors.green
                                                            .withAlpha(26)
                                                        : Colors.orange
                                                            .withAlpha(26),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                status == 'settled'
                                                    ? '정산 완료'
                                                    : '정산 전',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color:
                                                      status == 'settled'
                                                          ? Colors.green
                                                          : Colors.orange,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${expense.expenseDate.substring(0, 10)} · ${_getMemberName(expense.paidBy)} · ${_paymentTypeLabel(expense)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colors.textSecondary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        CurrencyUtil.formatAmount(
                                          expense.totalAmount,
                                          expense.currency,
                                        ),
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      if (expense.currency !=
                                              userBaseCurrency &&
                                          dashboardState.rates != null)
                                        Text(
                                          '≈ ${CurrencyUtil.formatAmount(CurrencyUtil.convertToBase(amount: expense.totalAmount, fromCurrency: expense.currency, base: userBaseCurrency, rates: dashboardState.rates), userBaseCurrency)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                              // 참여 멤버 아바타 + 설정 아이콘
                              if (expense.paymentType == 'personal') ...[
                                const SizedBox(height: 10),
                                const Divider(height: 1),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    SizedBox(
                                      width:
                                          splitMemberIds.isEmpty
                                              ? 0
                                              : 24 +
                                                  (splitMemberIds.length - 1) *
                                                      16,
                                      height: 24,
                                      child: Stack(
                                        children: [
                                          for (
                                            var i = 0;
                                            i < splitMemberIds.length;
                                            i++
                                          ) ...[
                                            Positioned(
                                              left: i * 16,
                                              child: Builder(
                                                builder: (context) {
                                                  final member =
                                                      widget.workspace.members
                                                          .where(
                                                            (m) =>
                                                                m.id ==
                                                                splitMemberIds[i],
                                                          )
                                                          .firstOrNull;
                                                  if (member == null) {
                                                    return const SizedBox.shrink();
                                                  }
                                                  return _buildMemberAvatar(
                                                    member,
                                                    radius: 12,
                                                  );
                                                },
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const Spacer(),
                                    if (status != 'settled')
                                      IconButton(
                                        onPressed:
                                            () => _showSplitEditor(expense),
                                        icon: const Icon(
                                          Icons.edit_note,
                                          size: 20,
                                          color: AppColors.primary,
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
                    );
                  }, childCount: filteredExpenses.length),
                ),
              ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 12),
          ),
        ],
      ),
      floatingActionButton:
          (!_isViewer)
              ? FloatingActionButton(
                onPressed: () {
                  GoRouter.of(
                    context,
                  ).push('/trips/${widget.workspace.trip.id}/expense/add');
                },
                backgroundColor: colors.primary,
                child: const Icon(Icons.add, color: Colors.white),
              )
              : null,
    );
  }
}

// getAvatarUrl helper imported from avatar_helper.dart
