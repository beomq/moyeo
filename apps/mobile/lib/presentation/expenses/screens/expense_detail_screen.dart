import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_member_card.dart';

class ExpenseDetailScreen extends ConsumerStatefulWidget {
  final String tripId;
  final String expenseId;

  const ExpenseDetailScreen({
    super.key,
    required this.tripId,
    required this.expenseId,
  });

  @override
  ConsumerState<ExpenseDetailScreen> createState() =>
      _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends ConsumerState<ExpenseDetailScreen> {
  bool _isLoading = false;
  bool _isEditingSplit = false;

  String? get _currentUserId => ref.read(currentUserProvider)?.id;

  Future<void> _toggleSettled(
    TripWorkspace workspace,
    Expense expense,
    String memberId,
    bool settled,
  ) async {
    final updatedSettled = Map<String, bool>.from(expense.settledSplits);
    updatedSettled[memberId] = settled;

    final updatedMemo = _rebuildMemo(expense, settledSplits: updatedSettled);

    final fullySettled = isExpenseFullySettled(
      expense.copyWith(settledSplits: updatedSettled),
      workspace.members,
    );
    final settlementStatus = fullySettled ? 'settled' : 'unsplit';

    setState(() => _isLoading = true);
    try {
      final result = await ref
          .read(expensesViewModelProvider(widget.tripId).notifier)
          .toggleSettlement(
            expenseId: expense.id,
            memberId: memberId,
            settled: settled,
            memo: updatedMemo,
            settlementStatus: settlementStatus,
          );

      result.when(
        success: (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(settled ? '수납 확인 완료' : '수납 확인 취소')),
            );
          }
        },
        failure: (e) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('수납 상태 업데이트 실패: $e')));
          }
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('수납 상태 업데이트 실패: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _rebuildMemo(
    Expense expense, {
    Map<String, bool>? settledSplits,
    Map<String, double>? splits,
    List<String>? excludedMembers,
    String? splitType,
    String? paymentType,
  }) {
    Map<String, dynamic> parsed;
    if (expense.note.startsWith('{') && expense.note.endsWith('}')) {
      try {
        parsed = jsonDecode(expense.note) as Map<String, dynamic>;
      } catch (_) {
        parsed = {};
      }
    } else {
      parsed = {};
    }

    parsed['memo'] = expense.note.startsWith('{') ? '' : expense.note;
    parsed['payerType'] = expense.payerType;
    parsed['payMethod'] = expense.payMethod;
    parsed['isDeposit'] = expense.isDeposit;
    parsed['usageType'] =
        expense.paymentType == 'personal' ? 'shared' : expense.paymentType;
    parsed['paymentType'] = paymentType ?? expense.paymentType;
    parsed['splitType'] = splitType ?? expense.splitType;
    parsed['excludedMembers'] = excludedMembers ?? expense.excludedMembers;
    parsed['splits'] = splits ?? expense.splits;
    parsed['settledSplits'] = settledSplits ?? expense.settledSplits;

    return jsonEncode(parsed);
  }

  Future<void> _deleteExpense(Expense expense) async {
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

    if (confirm == true) {
      try {
        final result = await ref
            .read(expensesViewModelProvider(widget.tripId).notifier)
            .deleteExpense(expense.id);

        result.when(
          success: (_) {
            if (mounted) context.pop();
          },
          failure: (e) {
            if (mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('경비 삭제 실패: $e')));
            }
          },
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('경비 삭제 실패: $e')));
        }
      }
    }
  }

  String _statusLabel(Expense expense) {
    if (expense.paymentType == 'private') return '나만 보기';
    if (expense.paymentType == 'common') return '공금 지출';
    if (expense.splitType == 'unconfigured') return '배분 미완료';
    if (expense.splitType == 'custom') return '개별 금액 정산';
    if (expense.excludedMembers.isNotEmpty) {
      return '${expense.excludedMembers.length}명 제외';
    }
    return '공동 1/N';
  }

  Color _statusColor(Expense expense) {
    if (expense.paymentType == 'private') return Colors.amber;
    if (expense.paymentType == 'common') return Colors.orange;
    if (expense.splitType == 'unconfigured') return Colors.grey;
    return AppColors.of(context).primary;
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    final metrics = AdaptiveLayout.of(context);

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
          TextButton(
            onPressed: () {
              context.pushExpenseEdit(widget.tripId, widget.expenseId);
            },
            child: Text(
              '수정',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.of(context).primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              final expense = workspaceState.maybeWhen(
                success:
                    (w) =>
                        w.expenses
                            .where((e) => e.id == widget.expenseId)
                            .firstOrNull,
                orElse: () => null,
              );
              if (expense != null) _deleteExpense(expense);
            },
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
                      .read(
                        tripWorkspaceViewModelProvider(widget.tripId).notifier,
                      )
                      .loadWorkspace(widget.tripId),
            ),
        success: (workspace) {
          final expense =
              workspace.expenses
                  .where((e) => e.id == widget.expenseId)
                  .firstOrNull;
          if (expense == null) {
            return const Center(child: Text('경비를 찾을 수 없습니다.'));
          }

          final baseCurrency = workspace.trip.baseCurrency;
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
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.s10,
                                    vertical: AppSpacing.s4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _statusColor(
                                      expense,
                                    ).withValues(alpha: 0.1),
                                    borderRadius: AppDecorations.borderMedium,
                                  ),
                                  child: Text(
                                    _statusLabel(expense),
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: _statusColor(expense),
                                    ),
                                  ),
                                ),
                              ],
                            ),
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
                                    CurrencyUtil.formatAmount(
                                      expense.totalAmount,
                                      expense.currency,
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
                                if (expense.currency != baseCurrency)
                                  Text(
                                    '≈ ${CurrencyUtil.formatAmount(expense.amountBase, baseCurrency)}',
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color:
                                          AppColors.of(context).textSecondary,
                                    ),
                                  ),
                              ],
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
                            '지분 정산 매칭 피드',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.of(context).textPrimary,
                            ),
                          ),
                          if (expense.paymentType == 'personal')
                            TextButton.icon(
                              onPressed: () {
                                setState(
                                  () => _isEditingSplit = !_isEditingSplit,
                                );
                              },
                              icon: Icon(
                                _isEditingSplit ? Icons.close : Icons.edit,
                                size: 16,
                              ),
                              label: Text(
                                _isEditingSplit ? '편집 취소' : '정산 인원/금액 세부 편집',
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

                      if (_isEditingSplit)
                        ExpenseSplitEditor(
                          expense: expense,
                          workspace: workspace,
                          showHeader: false,
                          onSaved:
                              () => setState(() => _isEditingSplit = false),
                        ),

                      // 멤버별 정산 리스트
                      if (!_isEditingSplit) ...[
                        if (expense.paymentType == 'private')
                          Container(
                            padding: AppSpacing.all20,
                            decoration: BoxDecoration(
                              color: AppColors.of(context).surface,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.lock_outline,
                                  color: AppColors.of(context).textSecondary,
                                ),
                                Gaps.h8,
                                Text(
                                  '이 지출은 개인 전용으로 등록되어 동행에게 노출되지 않습니다.',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 13,
                                    color: AppColors.of(context).textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (expense.paymentType == 'common')
                          Container(
                            padding: AppSpacing.all20,
                            decoration: BoxDecoration(
                              color: AppColors.of(context).surface,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              children: [
                                Icon(Icons.paid_outlined, color: Colors.orange),
                                Gaps.h8,
                                Text(
                                  '이 지출은 공금 예산에서 차감되며, 추가 정산이 필요하지 않습니다.',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 13,
                                    color: AppColors.of(context).textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (splits.isEmpty)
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
                                      widget.tripId,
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
                                    expense.paidBy == _currentUserId ||
                                    member.id == _currentUserId;

                                return ExpenseSplitMemberCard(
                                  member: member,
                                  expense: expense,
                                  share: share,
                                  settled: settled,
                                  isExcluded: isExcluded,
                                  isMemberPayer: isMemberPayer,
                                  isLoading: _isLoading,
                                  canToggle: canToggle,
                                  onToggle:
                                      () => _toggleSettled(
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
