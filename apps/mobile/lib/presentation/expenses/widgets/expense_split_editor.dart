import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_split_viewmodel.dart';

/// 경비 배분 편집의 금융 상태는 [ExpenseSplitViewModel]이 소유한다.
/// 이 위젯은 텍스트 입력 컨트롤러와 렌더링만 담당한다.
class ExpenseSplitEditor extends ConsumerWidget {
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

  // Until the ledger is attached, original shares must not be replaced.
  // Compatibility values are rendered as labels only, never parsed for RPCs.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripId = workspace.trip.id;
    final connected = ref.watch(expenseBackendProvider);
    final access = connected ? ref.watch(expenseAccessProvider(tripId)) : null;
    final row = access?.read.byExpenseId[expense.id];
    if (connected &&
        (row == null ||
            row.ledger != null ||
            !row.isShared ||
            !identical(expense, row.expense))) {
      return const Text('최신 지출 상세에서 분담을 확인해 주세요.');
    }
    final exact =
        row == null
            ? null
            : ref.watch(expenseDecimalsProvider(row)).asData?.value;
    if (row != null && exact == null) return const Text('이전 분담 금액 확인이 필요합니다.');
    final members = access?.members.values.toList() ?? workspace.members;
    final included =
        row?.participants.keys.toSet() ?? expense.splitMembers.toSet();
    final state = ExpenseSplitState(
      mode:
          expense.splitType == 'equal'
              ? ExpenseSplitMode.equal
              : ExpenseSplitMode.custom,
      excludedMemberIds: [
        for (final m in members)
          if (!included.contains(m.id)) m.id,
      ],
      splits: {
        for (final id in included)
          id:
              exact?.shares[id] != null
                  ? MoneyMinor.format(
                    exact!.shares[id]!,
                    exponent: access!.read.snapshot.exponent!,
                  )
                  : expense.splits[id]?.toString() ?? '—',
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) Text(expense.title, style: AppTextStyles.titleMedium),
        const Text('이전 분담 · 읽기 전용'),
        Text('기준 통화 ${workspace.trip.baseCurrency} · 원장 확정 후 분담을 변경할 수 있습니다.'),
        Gaps.h12,
        _SplitModeSelector(mode: state.mode),
        Gaps.h12,
        _MemberFields(
          members: members,
          state: state,
          currency: workspace.trip.baseCurrency,
        ),
        if (access != null &&
            access.editor &&
            expense.createdBy == access.viewer.userId)
          TextButton(
            onPressed: () {
              if (!access.read.current) return;
              if (showHeader) Navigator.of(context).pop();
              context.pushExpenseEdit(tripId, expense.id);
            },
            child: const Text('이전 기록 검토'),
          ),
      ],
    );
  }
}

class LedgerAllocationEditor extends ConsumerStatefulWidget {
  const LedgerAllocationEditor({
    super.key,
    required this.expense,
    required this.access,
  });
  final Expense expense;
  final ExpenseAccess access;
  @override
  ConsumerState<LedgerAllocationEditor> createState() =>
      _LedgerAllocationEditorState();
}

class _LedgerAllocationEditorState
    extends ConsumerState<LedgerAllocationEditor> {
  final Map<String, TextEditingController> _amountControllers = {};
  late final ExpenseSplitKey _splitKey;

  @override
  void initState() {
    super.initState();
    _splitKey = ExpenseSplitKey(
      tripId: widget.access.tripId,
      expenseId: widget.expense.id,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = ref.read(
        expenseSplitViewModelProvider(_splitKey).notifier,
      );
      final access = widget.access;
      final row = access.read.byExpenseId[widget.expense.id];
      if (row == null ||
          !access.canEdit(row) ||
          row.ledger == null ||
          row.reasons.isNotEmpty) {
        return;
      }
      controller.initialize(
        totalMinor: row.ledger!.baseAmountMinor,
        exponent: access.read.snapshot.exponent!,
        shares: {for (final s in row.shares) s.userId: s.amountMinor!},
        members: access.members.values.toList(),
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

  TextEditingController _controllerFor(String memberId, String amount) {
    return _amountControllers.putIfAbsent(
      memberId,
      () => TextEditingController(text: amount),
    );
  }

  void _syncAmountControllers(Map<String, String> splits) {
    for (final entry in _amountControllers.entries) {
      final nextText = splits[entry.key] ?? '0';
      if (entry.value.text != nextText) entry.value.text = nextText;
    }
  }

  void _selectMode(ExpenseSplitMode mode) {
    final controller = ref.read(
      expenseSplitViewModelProvider(_splitKey).notifier,
    );
    controller.selectMode(mode: mode);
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
      members: widget.access.members.values.toList(),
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
    final access = widget.access;
    String message;
    try {
      final result = await ref
          .read(expenseSplitViewModelProvider(_splitKey).notifier)
          .save(widget.expense, access);
      if (result == ExpenseSave.savedButRefreshFailed) return;
      message = '분담을 저장했습니다.';
    } on Exception catch (error) {
      message =
          error is FormatException
              ? error.message
              : error is ExpenseWriteError
              ? error.message
              : '분담을 저장할 수 없습니다.';
    }
    if (!mounted || access.viewer != ref.read(currentWorkspaceViewerProvider)) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(expenseSplitViewModelProvider(_splitKey));

    if (!state.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final expense = widget.expense;
    final members = widget.access.members.values.toList();
    final remainder = state.remainder;
    final currency = widget.access.read.snapshot.baseCurrency;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '기준 통화 분담 · ${formatMinorAmount(state.totalMinor!, currency, state.exponent)}',
        ),
        _SplitModeSelector(mode: state.mode, onSelected: _selectMode),
        Gaps.h16,
        _SplitHelpCard(
          text:
              state.mode == ExpenseSplitMode.equal
                  ? '정산에 참여하지 않는 동행인은 체크를 해제하세요.'
                  : '각 동행인의 실제 부담 금액을 입력하세요.',
        ),
        Gaps.h16,
        if (remainder == null)
          const _SplitHelpCard(text: '한 명 이상 포함하고 통화 자릿수에 맞는 0 이상의 금액을 입력하세요.')
        else if (remainder != BigInt.zero)
          _RemainderCard(
            remainder: remainder,
            currency: currency,
            exponent: state.exponent,
            onPushToPayer:
                state.included!.containsKey(expense.paidBy)
                    ? _pushRemainderToPayer
                    : null,
            onDistribute: _distributeRemainder,
          )
        else if (state.mode == ExpenseSplitMode.custom)
          _SplitHelpCard(text: '합계 금액과 일치합니다.', positive: true),
        _MemberFields(
          members: members,
          state: state,
          currency: currency,
          controllerFor: _controllerFor,
          onToggle: _toggleMember,
          onAmount:
              ref
                  .read(expenseSplitViewModelProvider(_splitKey).notifier)
                  .updateCustomAmount,
        ),
        Gaps.h24,
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: state.isSaving || !state.valid ? null : _save,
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

class _MemberFields extends StatelessWidget {
  const _MemberFields({
    required this.members,
    required this.state,
    required this.currency,
    this.controllerFor,
    this.onToggle,
    this.onAmount,
  });
  final List<TripMember> members;
  final ExpenseSplitState state;
  final String currency;
  final TextEditingController Function(String, String)? controllerFor;
  final ValueChanged<String>? onToggle;
  final void Function(String, String)? onAmount;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final metrics = AdaptiveLayout.of(context);
    return Column(
      children: [
        ...members.map((member) {
          final excluded = state.excludedMemberIds.contains(member.id);
          final amount = state.splits[member.id] ?? '0';
          final amountControl =
              !excluded && state.mode == ExpenseSplitMode.custom
                  ? _CustomAmountField(
                    controller: controllerFor?.call(member.id, amount),
                    initialText: amount,
                    isDark: isDark,
                    onChanged:
                        onAmount == null
                            ? null
                            : (value) => onAmount!(member.id, value),
                  )
                  : !excluded
                  ? _EqualAmountText(text: '$currency $amount')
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
                  onToggle:
                      onToggle == null ? null : () => onToggle!(member.id),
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
      ],
    );
  }
}

class _SplitModeSelector extends StatelessWidget {
  const _SplitModeSelector({required this.mode, this.onSelected});

  final ExpenseSplitMode mode;
  final ValueChanged<ExpenseSplitMode>? onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.catBackground,
        borderRadius: AppDecorations.borderLarge,
      ),
      child: TouchArea(
        padding: const EdgeInsets.all(AppSpacing.s4),
        child: Row(
          children: [
            _SplitModeButton(
              selected: mode == ExpenseSplitMode.equal,
              label: '공평한 1/N',
              icon: Icons.people_outline,
              onTap:
                  onSelected == null
                      ? null
                      : () => onSelected!(ExpenseSplitMode.equal),
            ),
            _SplitModeButton(
              selected: mode == ExpenseSplitMode.custom,
              label: '각자 메뉴 금액 입력',
              icon: Icons.receipt_long_outlined,
              onTap:
                  onSelected == null
                      ? null
                      : () => onSelected!(ExpenseSplitMode.custom),
            ),
          ],
        ),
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
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: TouchTarget(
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
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color:
                            selected
                                ? colors.textPrimary
                                : colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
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
        color:
            positive
                ? colors.successLight
                : colors.primary.withValues(alpha: 0.09),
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
    required this.exponent,
    required this.currency,
    required this.onPushToPayer,
    required this.onDistribute,
  });

  final BigInt remainder;
  final int exponent;
  final String currency;
  final VoidCallback? onPushToPayer;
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
            remainder > BigInt.zero
                ? '차액 ${formatMinorAmount(remainder, currency, exponent)} 발생'
                : '${formatMinorAmount(remainder.abs(), currency, exponent)} 초과',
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
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Checkbox(
          value: !isExcluded,
          onChanged: onToggle == null ? null : (_) => onToggle!(),
        ),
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
    required this.initialText,
    required this.isDark,
    required this.onChanged,
  });

  final TextEditingController? controller;
  final String initialText;
  final bool isDark;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      readOnly: onChanged == null,
      initialValue: controller == null ? initialText : null,
      key: controller == null ? ValueKey(initialText) : null,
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
