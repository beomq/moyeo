import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class ExpenseVisibilitySelector extends StatelessWidget {
  const ExpenseVisibilitySelector({
    super.key,
    required this.visibility,
    required this.onChanged,
  });

  final ExpenseVisibility visibility;
  final ValueChanged<ExpenseVisibility> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // A 430dp sheet has about 398dp after padding. Two Korean cards at
        // that width orphan the sentence ending, so stack before that point.
        final isCompact = constraints.maxWidth < 440;
        final options = [
          _VisibilityOption(
            visibility: ExpenseVisibility.trip,
            title: '여행 멤버와 공유',
            description: '멤버가 이 지출을 볼 수 있어요.',
            icon: Icons.group_outlined,
          ),
          _VisibilityOption(
            visibility: ExpenseVisibility.private,
            title: '나만 보기',
            description: '작성자만 이 지출을 볼 수 있어요.',
            icon: Icons.lock_outline,
          ),
        ];

        final cards = options
            .map(
              (option) => _VisibilityCard(
                option: option,
                selected: visibility == option.visibility,
                onTap: () => onChanged(option.visibility),
              ),
            )
            .toList(growable: false);

        if (isCompact) {
          return Column(
            key: const ValueKey('expense-visibility-options'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [cards.first, Gaps.h8, cards.last],
          );
        }
        return Row(
          key: const ValueKey('expense-visibility-options'),
          // This selector is also rendered inside a bottom-sheet scroll view,
          // where the vertical constraint is unbounded. Stretching a Row in
          // that context asks its children to take an infinite height.
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cards.first),
            Gaps.w8,
            Expanded(child: cards.last),
          ],
        );
      },
    );
  }
}

class _VisibilityOption {
  const _VisibilityOption({
    required this.visibility,
    required this.title,
    required this.description,
    required this.icon,
  });

  final ExpenseVisibility visibility;
  final String title;
  final String description;
  final IconData icon;
}

class _VisibilityCard extends StatelessWidget {
  const _VisibilityCard({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _VisibilityOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final borderColor = selected ? colors.primary : colors.border;
    final tint = context.primaryTint;
    final background = selected ? tint.fill : colors.surface;

    return Semantics(
      button: true,
      selected: selected,
      label: option.title,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 88),
        child: PressInk(
          onTap: onTap,
          decoration: BoxDecoration(
            color: background,
            borderRadius: AppDecorations.borderLarge,
            border: Border.all(color: borderColor),
          ),
          canRequestFocus: true,
          enableFeedback: true,
          child: Padding(
            padding: AppSpacing.all12,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  option.icon,
                  size: 18,
                  color: selected ? tint.text : colors.primary,
                ),
                Gaps.w8,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.title,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Gaps.h2,
                      Text(
                        option.description,
                        style: AppTextStyles.caption.copyWith(
                          color:
                              selected
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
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
