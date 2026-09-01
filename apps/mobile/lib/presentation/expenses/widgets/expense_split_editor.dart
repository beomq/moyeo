import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_split_viewmodel.dart';

/// 경비 배분 편집의 금융 상태는 [ExpenseSplitViewModel]이 소유한다.
/// 이 위젯은 텍스트 입력 컨트롤러와 렌더링만 담당한다.
class ExpenseSplitEditor extends ConsumerStatefulWidget {
  const ExpenseSplitEditor({
    super.key,
    required this.expense,
    required this.workspace,
    this.onSaved,
    this.showHeader = true,
  });

  final Expense expense;
  final TripWorkspace workspace;
  final VoidCallback? onSaved;
  final bool showHeader;

  @override
  ConsumerState<ExpenseSplitEditor> createState() => _ExpenseSplitEditorState();
}

class _ExpenseSplitEditorState extends ConsumerState<ExpenseSplitEditor> {
  final Map<String, TextEditingController> _amountControllers = {};
  late final ExpenseSplitKey _splitKey;

  @override
  void initState() {
    super.initState();
    _splitKey = ExpenseSplitKey(
      tripId: widget.workspace.trip.id,
      expenseId: widget.expense.id,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = ref.read(
        expenseSplitViewModelProvider(_splitKey).notifier,
      );
      controller.initialize(
        expense: widget.expense,
        members: widget.workspace.members,
      );
      _syncAmountControllers(
        ref.read(expenseSplitViewModelProvider(_splitKey)).splits,
      );
    });
  }

  @override
  void dispose() {
    for (final controller in _amountControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(String memberId, double amount) {
    return _amountControllers.putIfAbsent(
      memberId,
      () => TextEditingController(text: amount.toStringAsFixed(0)),
    );
  }

  void _syncAmountControllers(Map<String, double> splits) {
    for (final entry in _amountControllers.entries) {
      final nextText = (splits[entry.key] ?? 0).toStringAsFixed(0);
      if (entry.value.text != nextText) entry.value.text = nextText;
    }
  }

  void _selectMode(ExpenseSplitMode mode) {
    final controller = ref.read(
      expenseSplitViewModelProvider(_splitKey).notifier,
    );
    controller.selectMode(
      mode: mode,
      expense: widget.expense,
      members: widget.workspace.members,
    );
    _syncAmountControllers(
      ref.read(expenseSplitViewModelProvider(_splitKey)).splits,
    );
  }

  void _toggleMember(String memberId) {
    final controller = ref.read(
      expenseSplitViewModelProvider(_splitKey).notifier,
    );
    controller.toggleMember(
      memberId: memberId,
      expense: widget.expense,
      members: widget.workspace.members,
    );
    _syncAmountControllers(
      ref.read(expenseSplitViewModelProvider(_splitKey)).splits,
    );
  }

  void _pushRemainderToPayer() {
    final controller = ref.read(
      expenseSplitViewModelProvider(_splitKey).notifier,
    );
    controller.pushRemainderToPayer(widget.expense);
    _syncAmountControllers(
      ref.read(expenseSplitViewModelProvider(_splitKey)).splits,
    );
  }

  void _distributeRemainder() {
    final controller = ref.read(
      expenseSplitViewModelProvider(_splitKey).notifier,
    );
    controller.distributeRemainder(widget.expense);
    _syncAmountControllers(
      ref.read(expenseSplitViewModelProvider(_splitKey)).splits,
    );
  }

  Future<void> _save() async {
    final result = await ref
        .read(expenseSplitViewModelProvider(_splitKey).notifier)
        .save(expense: widget.expense, members: widget.workspace.members);
    if (!mounted) return;
    result.when(
      success: (_) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('정산 설정이 저장되었습니다.')));
        widget.onSaved?.call();
      },
      failure:
          (error) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('정산 설정 저장 실패: $error'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(expenseSplitViewModelProvider(_splitKey));
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final metrics = AdaptiveLayout.of(context);

    if (!state.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final expense = widget.expense;
    final members = widget.workspace.members;
    final remainder = state.remainderFor(expense);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) ...[
          _SplitHeader(expense: expense, members: members),
          Gaps.h24,
        ],
        _SplitModeSelector(mode: state.mode, onSelected: _selectMode),
        Gaps.h16,
        _SplitHelpCard(
          text:
              state.mode == ExpenseSplitMode.equal
                  ? '정산에 참여하지 않는 동행인은 체크를 해제하세요.'
                  : '각 동행인의 실제 부담 금액을 입력하세요.',
        ),
        Gaps.h16,
        if (remainder.abs() > 0.01)
          _RemainderCard(
            remainder: remainder,
            currency: expense.currency,
            onPushToPayer: _pushRemainderToPayer,
            onDistribute: _distributeRemainder,
          )
        else if (state.mode == ExpenseSplitMode.custom)
          _SplitHelpCard(text: '합계 금액과 일치합니다.', positive: true),
        ...members.map((member) {
          final excluded = state.excludedMemberIds.contains(member.id);
          final amount = state.splits[member.id] ?? 0;
          final amountControl =
              !excluded && state.mode == ExpenseSplitMode.custom
                  ? _CustomAmountField(
                    controller: _controllerFor(member.id, amount),
                    isDark: isDark,
                    onChanged:
                        (value) => ref
                            .read(
                              expenseSplitViewModelProvider(_splitKey).notifier,
                            )
                            .updateCustomAmount(member.id, value),
                  )
                  : !excluded
                  ? _EqualAmountText(
                    text: CurrencyUtil.formatAmount(amount, expense.currency),
                  )
                  : null;
          return Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.s10),
            padding: AppSpacing.all14,
            decoration: BoxDecoration(
              color: excluded ? colors.catBackground : colors.surface,
              borderRadius: AppDecorations.borderLarge,
              border: Border.all(
                color: excluded ? Colors.transparent : colors.border,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stacked =
                    state.mode == ExpenseSplitMode.custom &&
                    !excluded &&
                    constraints.maxWidth < 300;
                final memberInfo = _MemberSplitInfo(
                  member: member,
                  isExcluded: excluded,
                  onToggle: () => _toggleMember(member.id),
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      memberInfo,
                      if (amountControl != null) ...[Gaps.h10, amountControl],
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: memberInfo),
                    if (amountControl != null) ...[
                      Gaps.w10,
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: metrics.isCompact ? 88 : 110,
                          maxWidth: metrics.isCompact ? 120 : 148,
                        ),
                        child: amountControl,
                      ),
                    ],
                  ],
                );
              },
            ),
          );
        }),
        Gaps.h24,
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: state.isSaving || remainder.abs() > 0.01 ? null : _save,
            child:
                state.isSaving
                    ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                    : const Text('설정 변경 저장'),
          ),
        ),
      ],
    );
  }
}

class _SplitHeader extends StatelessWidget {
  const _SplitHeader({required this.expense, required this.members});

  final Expense expense;
  final List<TripMember> members;

  @override
  Widget build(BuildContext context) {
    final payer =
        members.where((member) => member.id == expense.paidBy).firstOrNull;
    return Container(
      padding: AppSpacing.all20,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: AppDecorations.borderXLarge,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            expense.title,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Gaps.h4,
          Text(
            '${expense.expenseDate.substring(0, 10)} · 결제인: ${payer?.name ?? ''}',
            style: AppTextStyles.caption.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          Gaps.h16,
          Text(
            CurrencyUtil.formatAmount(expense.totalAmount, expense.currency),
            style: AppTextStyles.titleLarge.copyWith(
              fontSize: 28,
              color: context.colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SplitModeSelector extends StatelessWidget {
  const _SplitModeSelector({required this.mode, required this.onSelected});

  final ExpenseSplitMode mode;
  final ValueChanged<ExpenseSplitMode> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s4),
      decoration: BoxDecoration(
        color: context.colors.catBackground,
        borderRadius: AppDecorations.borderLarge,
      ),
      child: Row(
        children: [
          _SplitModeButton(
            selected: mode == ExpenseSplitMode.equal,
            label: '공평한 1/N',
            icon: Icons.people_outline,
            onTap: () => onSelected(ExpenseSplitMode.equal),
          ),
          _SplitModeButton(
            selected: mode == ExpenseSplitMode.custom,
            label: '각자 메뉴 금액 입력',
            icon: Icons.receipt_long_outlined,
            onTap: () => onSelected(ExpenseSplitMode.custom),
          ),
        ],
      ),
    );
  }
}

class _SplitModeButton extends StatelessWidget {
  const _SplitModeButton({
    required this.selected,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppDecorations.borderMedium,
          child: Container(
            padding: AppSpacing.v12,
            decoration: BoxDecoration(
              color: selected ? colors.surface : Colors.transparent,
              borderRadius: AppDecorations.borderMedium,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: colors.textPrimary),
                Gaps.w6,
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color:
                          selected ? colors.textPrimary : colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SplitHelpCard extends StatelessWidget {
  const _SplitHelpCard({required this.text, this.positive = false});

  final String text;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.s16),
      padding: AppSpacing.all14,
      decoration: BoxDecoration(
        color: positive ? colors.successLight : colors.primaryLight,
        borderRadius: AppDecorations.borderLarge,
      ),
      child: Row(
        children: [
          Icon(
            positive ? Icons.check_circle_outline : Icons.lightbulb_outline,
            size: 18,
            color: positive ? colors.success : colors.primary,
          ),
          Gaps.w8,
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RemainderCard extends StatelessWidget {
  const _RemainderCard({
    required this.remainder,
    required this.currency,
    required this.onPushToPayer,
    required this.onDistribute,
  });

  final double remainder;
  final String currency;
  final VoidCallback onPushToPayer;
  final VoidCallback onDistribute;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.s16),
      padding: AppSpacing.all16,
      decoration: BoxDecoration(
        color: colors.dangerLight,
        borderRadius: AppDecorations.borderLarge,
        border: Border.all(color: colors.danger),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            remainder > 0
                ? '차액 ${CurrencyUtil.formatAmount(remainder, currency)} 발생'
                : '${CurrencyUtil.formatAmount(remainder.abs(), currency)} 초과',
            style: AppTextStyles.bodySmall.copyWith(
              color: colors.danger,
              fontWeight: FontWeight.w700,
            ),
          ),
          Gaps.h10,
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 320;
              final push = OutlinedButton(
                onPressed: onPushToPayer,
                child: const Text('결제자에게 몰아주기'),
              );
              final distribute = OutlinedButton(
                onPressed: onDistribute,
                child: const Text('균등 분배'),
              );
              return stacked
                  ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [push, Gaps.h8, distribute],
                  )
                  : Row(
                    children: [
                      Expanded(child: push),
                      Gaps.w8,
                      Expanded(child: distribute),
                    ],
                  );
            },
          ),
        ],
      ),
    );
  }
}

class _MemberSplitInfo extends StatelessWidget {
  const _MemberSplitInfo({
    required this.member,
    required this.isExcluded,
    required this.onToggle,
  });

  final TripMember member;
  final bool isExcluded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Checkbox(value: !isExcluded, onChanged: (_) => onToggle()),
        Gaps.w8,
        AppAvatar(
          avatarUrl: member.avatarUrl,
          name: member.name,
          radius: 18,
          backgroundColor: colors.primary.withValues(alpha: 0.12),
          textStyle: AppTextStyles.caption.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Gaps.w12,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                member.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isExcluded ? colors.textSecondary : colors.textPrimary,
                ),
              ),
              Text(
                isExcluded ? '정산에서 제외' : '정산 대상',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  color: isExcluded ? colors.textSecondary : colors.primary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CustomAmountField extends StatelessWidget {
  const _CustomAmountField({
    required this.controller,
    required this.isDark,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool isDark;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.right,
      decoration: InputDecoration(
        filled: true,
        fillColor:
            isDark ? context.colors.catBackground : context.colors.background,
        hintText: '0',
        border: OutlineInputBorder(
          borderRadius: AppDecorations.borderMedium,
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12,
          vertical: AppSpacing.s10,
        ),
      ),
      style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700),
      onChanged: onChanged,
    );
  }
}

class _EqualAmountText extends StatelessWidget {
  const _EqualAmountText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: AppTextStyles.bodySmall.copyWith(
        fontWeight: FontWeight.w700,
        color: context.colors.textPrimary,
      ),
    );
  }
}
