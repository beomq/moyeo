import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';

class ExpensePayerDropdown extends ConsumerStatefulWidget {
  const ExpensePayerDropdown({
    super.key,
    required this.access,
    required this.members,
    required this.labels,
    required this.value,
    required this.onChanged,
    this.decoration,
  });

  final ExpenseAccess? access;
  final Iterable<TripMember> members;
  final SettlementMemberLabels labels;
  final String? value;
  final ValueChanged<String>? onChanged;
  final InputDecoration? decoration;

  @override
  ConsumerState<ExpensePayerDropdown> createState() =>
      _ExpensePayerDropdownState();
}

class _ExpensePayerDropdownState extends ConsumerState<ExpensePayerDropdown> {
  // The menu route retains the old items but calls the latest onChanged.
  // Even the same ID may have left and rejoined while it was open.
  ExpenseAccess? _openedWith;

  void _select(String? id) {
    final opened = _openedWith;
    _openedWith = null;
    if (id == null || !identical(opened, widget.access)) return;
    if (opened != null) {
      final current = ref.read(expenseAccessProvider(opened.tripId));
      if (!identical(opened, current) || !opened.editor) return;
    }
    widget.onChanged?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    final decoration = widget.decoration;
    final button = DropdownButton<String>(
      value: widget.value,
      hint: const Text('선택'),
      // The compact page button is narrower than a numbered name. Let the
      // popup use its own width; the sheet already has a full-width field.
      menuWidth: decoration == null ? 240 : null,
      padding:
          decoration == null
              ? null
              : const EdgeInsetsDirectional.only(
                start: AppSpacing.s16,
                end: AppSpacing.s12,
              ),
      isExpanded: true,
      underline: const SizedBox.shrink(),
      items: [
        for (final member in widget.members)
          DropdownMenuItem(
            value: member.id,
            child: ExpenseMemberLabel(widget.labels.label(member.id)),
          ),
      ],
      onTap: () => _openedWith = widget.access,
      onChanged:
          widget.onChanged == null || widget.access?.editor == false
              ? null
              : _select,
    );
    if (decoration == null) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: IntrinsicWidth(
          child: Material(
            type: MaterialType.transparency,
            borderRadius: AppDecorations.borderSmall,
            clipBehavior: Clip.antiAlias,
            child: button,
          ),
        ),
      );
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(
        builder:
            (context) => MergeSemantics(
              child: Stack(
                children: [
                  InputDecorator(
                    decoration: decoration,
                    isFocused: Focus.of(context).hasFocus,
                    child: Gaps.h24,
                  ),
                  // The entire outlined field, not just its text, opens the menu.
                  Positioned.fill(
                    child: Material(
                      type: MaterialType.transparency,
                      borderRadius: switch (decoration.border) {
                        OutlineInputBorder(:final borderRadius) => borderRadius,
                        _ => null,
                      },
                      clipBehavior: Clip.antiAlias,
                      child: button,
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}

class ExpenseMemberLabel extends StatelessWidget {
  const ExpenseMemberLabel(this.label, {super.key, this.style});

  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Text(
      label,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

/// Keep the dropdown route's owner mounted through a read barrier. Disposing
/// it during a modal rebuild would remove the route while the tree is locked.
class ExpenseFormBody extends StatefulWidget {
  const ExpenseFormBody({super.key, this.form, this.recovery})
    : assert((form == null) != (recovery == null));

  final Widget? form;
  final Widget? recovery;

  @override
  State<ExpenseFormBody> createState() => _ExpenseFormBodyState();
}

class _ExpenseFormBodyState extends State<ExpenseFormBody> {
  Widget? _suspended;

  @override
  void didUpdateWidget(ExpenseFormBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.form != null) {
      _suspended = null;
    } else {
      _suspended ??= oldWidget.form;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (widget.form ?? _suspended case final form?)
          Visibility(
            visible: widget.recovery == null,
            maintainState: true,
            child: form,
          ),
        if (widget.recovery case final recovery?) recovery,
      ],
    );
  }
}
