import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/avatar_helper.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

/// 경비 배분 편집 위젯.
/// 상세 화면에 인라인으로 삽입하거나 바텀시트로 사용한다.
class ExpenseSplitEditor extends ConsumerStatefulWidget {
  final Expense expense;
  final TripWorkspace workspace;
  final VoidCallback? onSaved;
  final bool showHeader;

  const ExpenseSplitEditor({
    super.key,
    required this.expense,
    required this.workspace,
    this.onSaved,
    this.showHeader = true,
  });

  @override
  ConsumerState<ExpenseSplitEditor> createState() => _ExpenseSplitEditorState();
}

class _ExpenseSplitEditorState extends ConsumerState<ExpenseSplitEditor> {
  String _splitMode = 'equal'; // 'equal' | 'custom'
  late List<String> _excludedMembers;
  late Map<String, double> _splits;
  bool _isLoading = false;

  final Map<String, TextEditingController> _customControllers = {};

  @override
  void initState() {
    super.initState();
    _excludedMembers = List<String>.from(widget.expense.excludedMembers);
    _splits = Map<String, double>.from(widget.expense.splits);
    _convertSplitsFromBaseToExpense();
  }

  void _convertSplitsFromBaseToExpense() {
    final fx = widget.expense.fxRate;
    if (fx > 0 && fx != 1.0) {
      _splits = {
        for (final entry in _splits.entries) entry.key: entry.value / fx,
      };
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _initialize(widget.expense, widget.workspace.members);
  }

  @override
  void dispose() {
    for (final c in _customControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _initialize(Expense expense, List<TripMember> members) {
    _splitMode = expense.splitType == 'custom' ? 'custom' : 'equal';

    if (_splits.isEmpty && _splitMode == 'equal') {
      final targetIds =
          members
              .map((m) => m.id)
              .where((id) => !_excludedMembers.contains(id))
              .toList();
      if (targetIds.isNotEmpty) {
        final share = expense.totalAmount / targetIds.length;
        for (final id in targetIds) {
          _splits[id] = share;
        }
      }
    }

    for (final member in members) {
      if (!_customControllers.containsKey(member.id)) {
        _customControllers[member.id] = TextEditingController(
          text: (_splits[member.id] ?? 0.0).toStringAsFixed(0),
        );
      }
    }
  }

  double get _totalSplit => _splits.values.fold(0.0, (sum, v) => sum + v);

  double get _remainder => widget.expense.totalAmount - _totalSplit;

  void _recalculateEqual(Expense expense, List<TripMember> members) {
    final targetIds =
        members
            .map((m) => m.id)
            .where((id) => !_excludedMembers.contains(id))
            .toList();

    if (targetIds.isEmpty) {
      _splits = {};
      return;
    }

    final noDecimal = expense.currency == 'KRW' || expense.currency == 'JPY';
    final factor = noDecimal ? 1.0 : 100.0;
    final rawShare = expense.totalAmount / targetIds.length;
    final share = (rawShare * factor).floorToDouble() / factor;

    _splits = {};
    var assigned = 0.0;
    for (var i = 0; i < targetIds.length - 1; i++) {
      _splits[targetIds[i]] = share;
      assigned += share;
    }
    _splits[targetIds.last] = expense.totalAmount - assigned;

    _updateControllers();
  }

  void _updateControllers() {
    for (final entry in _customControllers.entries) {
      final value = _splits[entry.key] ?? 0.0;
      entry.value.text = value.toStringAsFixed(0);
    }
  }

  void _applyCustomInputs() {
    for (final entry in _customControllers.entries) {
      _splits[entry.key] =
          double.tryParse(entry.value.text.replaceAll(',', '')) ?? 0.0;
    }
  }

  void _pushRemainderToPayer() {
    if (_remainder.abs() < 0.01) return;
    setState(() {
      _splits[widget.expense.paidBy] =
          (_splits[widget.expense.paidBy] ?? 0.0) + _remainder;
      _updateControllers();
    });
  }

  void _distributeRemainder() {
    if (_remainder.abs() < 0.01) return;
    setState(() {
      final targetIds =
          _splits.keys.where((id) => !_excludedMembers.contains(id)).toList();
      if (targetIds.isEmpty) return;

      final share = _remainder / targetIds.length;
      for (final id in targetIds) {
        _splits[id] = (_splits[id] ?? 0.0) + share;
      }
      _updateControllers();
    });
  }

  Future<void> _save() async {
    final expense = widget.expense;
    final members = widget.workspace.members;

    if (_splitMode == 'custom') {
      _applyCustomInputs();
    }

    final targetIds = members
        .map((m) => m.id)
        .where((id) => !_excludedMembers.contains(id));
    final expenseSplits = {for (final id in targetIds) id: _splits[id] ?? 0.0};

    if (!expenseSplits.containsKey(expense.paidBy) &&
        !_excludedMembers.contains(expense.paidBy)) {
      expenseSplits[expense.paidBy] = 0.0;
    }

    final fx = expense.fxRate > 0 ? expense.fxRate : 1.0;
    final finalSplits = {
      for (final entry in expenseSplits.entries) entry.key: entry.value * fx,
    };

    final memo = _rebuildMemo(
      splitType: _splitMode,
      excludedMembers: _excludedMembers,
      splits: finalSplits,
    );

    setState(() => _isLoading = true);

    try {
      final client = Supabase.instance.client;

      await client
          .from('expenses')
          .update({
            'memo': memo,
            'split_type': _splitMode == 'custom' ? 'item' : 'equal',
          })
          .eq('id', expense.id);

      final existing = await client
          .from('expense_participants')
          .select('id, user_id')
          .eq('expense_id', expense.id);

      final existingMap = {
        for (final p in existing as List<dynamic>)
          p['user_id'] as String: p['id'] as String,
      };

      for (final entry in finalSplits.entries) {
        final isSettled = expense.settledSplits[entry.key] ?? false;
        if (existingMap.containsKey(entry.key)) {
          await client
              .from('expense_participants')
              .update({'amount': entry.value, 'is_settled': isSettled})
              .eq('id', existingMap[entry.key]!);
        } else {
          await client.from('expense_participants').insert({
            'expense_id': expense.id,
            'user_id': entry.key,
            'amount': entry.value,
            'is_settled': isSettled,
          });
        }
      }

      for (final userId in _excludedMembers) {
        if (existingMap.containsKey(userId)) {
          await client
              .from('expense_participants')
              .delete()
              .eq('id', existingMap[userId]!);
        }
      }

      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id, includePhotos: false);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('정산 설정이 저장되었습니다.')));
        widget.onSaved?.call();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('정산 설정 저장 실패: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _rebuildMemo({
    required String splitType,
    required List<String> excludedMembers,
    required Map<String, double> splits,
  }) {
    final expense = widget.expense;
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
    parsed['paymentType'] = expense.paymentType;
    parsed['splitType'] = splitType;
    parsed['excludedMembers'] = excludedMembers;
    parsed['splits'] = splits;
    parsed['settledSplits'] = expense.settledSplits;

    return jsonEncode(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final expense = widget.expense;
    final members = widget.workspace.members;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) ...[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF161619) : Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  expense.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${expense.expenseDate.substring(0, 10)} · 결제인: ${members.where((m) => m.id == expense.paidBy).firstOrNull?.name ?? ''}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  CurrencyUtil.formatAmount(
                    expense.totalAmount,
                    expense.currency,
                  ),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],

        // 정산 계산 설정 토글
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E24) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              _buildModeTab('equal', '공평한 1/N', Icons.people_outline),
              _buildModeTab(
                'custom',
                '각자 메뉴 금액 입력',
                Icons.receipt_long_outlined,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 안내 문구
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.lightbulb_outline, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '체크를 해제해서 이번 지출에 관여되지 않은 사람을 제외핸보세요.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 차액 배너
        if (_remainder.abs() > 0.01)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _remainder > 0
                      ? '차액 ${CurrencyUtil.formatAmount(_remainder, expense.currency)} 발생'
                      : '${CurrencyUtil.formatAmount(_remainder.abs(), expense.currency)} 초과',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.red,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _pushRemainderToPayer,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: const BorderSide(color: Colors.red),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          '결제자에게 몰아주기',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _distributeRemainder,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: const BorderSide(color: Colors.red),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          '균등 분배',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (_splitMode == 'custom')
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.green.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green),
                SizedBox(width: 8),
                Text(
                  '합계 금액과 일치합니다.',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.green,
                  ),
                ),
              ],
            ),
          ),

        // 멤버 리스트
        ...members.map((member) {
          final isExcluded = _excludedMembers.contains(member.id);
          final controller = _customControllers[member.id];

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color:
                  isExcluded
                      ? (isDark
                          ? const Color(0xFF1E1E24)
                          : Colors.grey.shade100)
                      : (isDark ? const Color(0xFF161619) : Colors.white),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color:
                    isExcluded
                        ? Colors.transparent
                        : (isDark
                            ? const Color(0xFF1E1E24)
                            : Colors.grey.shade100),
              ),
            ),
            child: Row(
              children: [
                Checkbox(
                  value: !isExcluded,
                  onChanged: (_) {
                    setState(() {
                      if (isExcluded) {
                        _excludedMembers.remove(member.id);
                      } else {
                        _excludedMembers.add(member.id);
                      }
                      if (_splitMode == 'equal') {
                        _recalculateEqual(expense, members);
                      } else {
                        _applyCustomInputs();
                      }
                    });
                  },
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primary.withAlpha(20),
                  backgroundImage:
                      member.avatarUrl != null &&
                              getAvatarUrl(member.avatarUrl!).isNotEmpty
                          ? NetworkImage(getAvatarUrl(member.avatarUrl!))
                          : null,
                  child:
                      member.avatarUrl == null ||
                              getAvatarUrl(member.avatarUrl!).isEmpty
                          ? Text(
                            member.name.isNotEmpty
                                ? member.name.substring(0, 1)
                                : 'M',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          )
                          : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        member.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color:
                              isExcluded
                                  ? AppColors.textSecondary
                                  : AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        isExcluded ? '정산에서 제외' : '정산 대상',
                        style: TextStyle(
                          fontSize: 11,
                          color: isExcluded ? Colors.grey : AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isExcluded && _splitMode == 'custom')
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: controller,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textAlign: TextAlign.right,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor:
                            isDark
                                ? const Color(0xFF1E1E24)
                                : const Color(0xFFF9FAFB),
                        hintText: '0',
                        hintStyle: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      onChanged: (_) {
                        setState(() {
                          _applyCustomInputs();
                        });
                      },
                    ),
                  )
                else if (!isExcluded)
                  Text(
                    CurrencyUtil.formatAmount(
                      _splits[member.id] ?? 0.0,
                      expense.currency,
                    ),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
              ],
            ),
          );
        }),

        const SizedBox(height: 24),

        // 하단 저장 버튼
        Row(
          children: [
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed:
                    (_isLoading || _remainder.abs() > 0.01) ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child:
                    _isLoading
                        ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                        : const Text(
                          '설정 변경 저장',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildModeTab(String value, String label, IconData icon) {
    final isSelected = _splitMode == value;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _splitMode = value;
            if (value == 'equal') {
              _recalculateEqual(widget.expense, widget.workspace.members);
            } else {
              _splits = {};
              for (final member in widget.workspace.members) {
                if (!_excludedMembers.contains(member.id)) {
                  _splits[member.id] = 0.0;
                }
              }
              _updateControllers();
            }
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color:
                isSelected
                    ? (isDark ? const Color(0xFF161619) : Colors.white)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow:
                isSelected
                    ? [
                      BoxShadow(
                        color:
                            isDark
                                ? Colors.black26
                                : Colors.black.withValues(alpha: 0.05),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ]
                    : [],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: AppColors.textPrimary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color:
                      isSelected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
