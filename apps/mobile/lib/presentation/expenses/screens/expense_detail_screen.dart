import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/avatar_helper.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_editor.dart';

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

  String? get _currentUserId => Supabase.instance.client.auth.currentUser?.id;

  Future<void> _toggleSettled(
    TripWorkspace workspace,
    Expense expense,
    String memberId,
    bool settled,
  ) async {
    final client = Supabase.instance.client;
    final updatedSettled = Map<String, bool>.from(expense.settledSplits);
    updatedSettled[memberId] = settled;

    final updatedMemo = _rebuildMemo(expense, settledSplits: updatedSettled);

    setState(() => _isLoading = true);
    try {
      await client
          .from('expenses')
          .update({'memo': updatedMemo})
          .eq('id', expense.id);

      // participants 테이블 동기화
      final existing =
          await client
              .from('expense_participants')
              .select('id')
              .eq('expense_id', expense.id)
              .eq('user_id', memberId)
              .maybeSingle();

      if (existing != null) {
        await client
            .from('expense_participants')
            .update({
              'is_settled': settled,
              'settled_at': settled ? DateTime.now().toIso8601String() : null,
            })
            .eq('id', existing['id'] as String);
      }

      await _syncSettlementStatus(expense, workspace, updatedSettled);

      await ref
          .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
          .loadWorkspace(widget.tripId, includePhotos: false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(settled ? '수납 확인 완료' : '수납 확인 취소')),
        );
      }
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

  Future<void> _syncSettlementStatus(
    Expense expense,
    TripWorkspace workspace,
    Map<String, bool> settledSplits,
  ) async {
    final fullySettled = isExpenseFullySettled(
      expense.copyWith(settledSplits: settledSplits),
      workspace.members,
    );
    final newStatus = fullySettled ? 'settled' : 'unsplit';
    if (newStatus != (expense.settlementStatus ?? 'unsplit')) {
      await Supabase.instance.client
          .from('expenses')
          .update({'settlement_status': newStatus})
          .eq('id', expense.id);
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
    final client = Supabase.instance.client;
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('경비 내역 삭제'),
            content: const Text('이 경비 기록을 삭제하시겠습니까?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('삭제'),
              ),
            ],
          ),
    );

    if (confirm == true) {
      try {
        await client.from('expenses').delete().eq('id', expense.id);
        await ref
            .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
            .loadWorkspace(widget.tripId, includePhotos: false);
        if (mounted) context.pop();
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
    return AppColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      tripWorkspaceViewModelProvider(widget.tripId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: const Text(
          '지출 상세 내용',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              context.push(
                '/trips/${widget.tripId}/expense/${widget.expenseId}/edit',
              );
            },
            child: const Text(
              '수정',
              style: TextStyle(
                color: AppColors.primary,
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
            child: const Text(
              '삭제',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      body: workspaceState.when(
        initial:
            () => const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
        loading:
            () => const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
        error: (msg) => Center(child: Text(msg)),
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
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 상단 요약 카드
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF161619) : Colors.white,
                      borderRadius: BorderRadius.circular(24),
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
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _statusColor(
                                  expense,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _statusLabel(expense),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _statusColor(expense),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${expense.expenseDate.substring(0, 10)} · 결제인: ${_getMemberName(workspace.members, expense.paidBy)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              CurrencyUtil.formatAmount(
                                expense.totalAmount,
                                expense.currency,
                              ),
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (expense.currency != baseCurrency)
                              Text(
                                '≈ ${CurrencyUtil.formatAmount(expense.amountBase, baseCurrency)}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // 지분 정산 매칭 피드 헤더
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '지분 정산 매칭 피드',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (expense.paymentType == 'personal')
                        TextButton.icon(
                          onPressed: () {
                            setState(() => _isEditingSplit = !_isEditingSplit);
                          },
                          icon: Icon(
                            _isEditingSplit ? Icons.close : Icons.edit,
                            size: 16,
                          ),
                          label: Text(
                            _isEditingSplit ? '편집 취소' : '정산 인원/금액 세부 편집',
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (_isEditingSplit)
                    ExpenseSplitEditor(
                      expense: expense,
                      workspace: workspace,
                      showHeader: false,
                      onSaved: () => setState(() => _isEditingSplit = false),
                    ),

                  // 멤버별 정산 리스트
                  if (!_isEditingSplit) ...[
                    if (expense.paymentType == 'private')
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color:
                              isDark ? const Color(0xFF161619) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Column(
                          children: [
                            Icon(
                              Icons.lock_outline,
                              color: AppColors.textSecondary,
                            ),
                            SizedBox(height: 8),
                            Text(
                              '이 지출은 개인 전용으로 등록되어 동행에게 노출되지 않습니다.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (expense.paymentType == 'common')
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color:
                              isDark ? const Color(0xFF161619) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Column(
                          children: [
                            Icon(Icons.paid_outlined, color: Colors.orange),
                            SizedBox(height: 8),
                            Text(
                              '이 지출은 공금 예산에서 차감되며, 추가 정산이 필요하지 않습니다.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (splits.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color:
                              isDark ? const Color(0xFF161619) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          children: [
                            const Text(
                              '아직 정산 배분이 설정되지 않았습니다.',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              onPressed: () {
                                GoRouter.of(context).push(
                                  '/trips/${widget.tripId}/expense/${expense.id}/split',
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text('배분 설정하기'),
                            ),
                          ],
                        ),
                      )
                    else
                      ...workspace.members
                          .where((m) => splits.containsKey(m.id))
                          .map((member) {
                            final isMemberPayer = member.id == expense.paidBy;
                            final share = splits[member.id] ?? 0.0;
                            final settled =
                                expense.settledSplits[member.id] ?? false;
                            final isExcluded = expense.excludedMembers.contains(
                              member.id,
                            );

                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color:
                                    isDark
                                        ? const Color(0xFF161619)
                                        : Colors.white,
                                borderRadius: BorderRadius.circular(20),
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
                                      CircleAvatar(
                                        radius: 20,
                                        backgroundColor: AppColors.primary
                                            .withAlpha(20),
                                        backgroundImage:
                                            member.avatarUrl != null &&
                                                    getAvatarUrl(
                                                      member.avatarUrl!,
                                                    ).isNotEmpty
                                                ? NetworkImage(
                                                  getAvatarUrl(
                                                    member.avatarUrl!,
                                                  ),
                                                )
                                                : null,
                                        child:
                                            member.avatarUrl == null ||
                                                    getAvatarUrl(
                                                      member.avatarUrl!,
                                                    ).isEmpty
                                                ? Text(
                                                  member.name.isNotEmpty
                                                      ? member.name.substring(
                                                        0,
                                                        1,
                                                      )
                                                      : 'M',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppColors.primary,
                                                  ),
                                                )
                                                : null,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Text(
                                                  member.name,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight:
                                                        isMemberPayer
                                                            ? FontWeight.bold
                                                            : FontWeight.normal,
                                                    color:
                                                        AppColors.textPrimary,
                                                  ),
                                                ),
                                                if (isMemberPayer) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.primary
                                                          .withValues(
                                                            alpha: 0.1,
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            6,
                                                          ),
                                                    ),
                                                    child: const Text(
                                                      '결제인',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color:
                                                            AppColors.primary,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                                if (isExcluded) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color:
                                                          Colors.grey.shade200,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            6,
                                                          ),
                                                    ),
                                                    child: const Text(
                                                      '대상제외',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color:
                                                            AppColors
                                                                .textSecondary,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              isExcluded
                                                  ? '이 멤버는 정산에서 제외되었습니다.'
                                                  : '각자 지분율',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            isExcluded
                                                ? '0원'
                                                : CurrencyUtil.formatAmount(
                                                  share,
                                                  expense.currency,
                                                ),
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color:
                                                  isExcluded
                                                      ? AppColors.textSecondary
                                                      : AppColors.textPrimary,
                                            ),
                                          ),
                                          if (!isMemberPayer && !isExcluded)
                                            _buildSettlementButton(
                                              workspace,
                                              expense,
                                              member,
                                              settled,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }),
                  ],

                  const SizedBox(height: 24),

                  // 하단 버튼
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => context.pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E293B),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        '경비 목록 전체 보기',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSettlementButton(
    TripWorkspace workspace,
    Expense expense,
    TripMember member,
    bool settled,
  ) {
    final canToggle =
        expense.paidBy == _currentUserId || member.id == _currentUserId;

    return GestureDetector(
      onTap:
          canToggle && !_isLoading
              ? () => _toggleSettled(workspace, expense, member.id, !settled)
              : null,
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color:
              settled ? Colors.green.withValues(alpha: 0.1) : AppColors.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          settled ? '완료 취소' : '정산 완료',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: settled ? Colors.green : Colors.white,
          ),
        ),
      ),
    );
  }

  String _getMemberName(List<TripMember> members, String userId) {
    return members.where((m) => m.id == userId).firstOrNull?.name ??
        '알 수 없는 멤버';
  }
}
