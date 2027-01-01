import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';

enum AppChipVariant { neutral, primary, destructive }

/// Shared selectable/action chip with disabled, selected, destructive,
/// compact, and loading states.
class AppChip extends StatelessWidget {
  static const double minInteractiveSize = 44;

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final AppChipVariant variant;
  final bool selected;
  final bool enabled;
  final bool compact;
  final bool isLoading;

  const AppChip({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.variant = AppChipVariant.neutral,
    this.selected = false,
    this.enabled = true,
    this.compact = false,
    this.isLoading = false,
  });

  bool get _isInteractive => onTap != null;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = _foregroundColor(context);
    final background = _backgroundColor(context);
    final border = _borderColor(colors);
    final effectiveOnTap = enabled && !isLoading ? onTap : null;
    final verticalPadding = compact ? AppSpacing.s6 : AppSpacing.s8;

    Widget content = AnimatedOpacity(
      duration: const Duration(milliseconds: 120),
      opacity: enabled ? 1 : 0.52,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLoading) ...[
            SizedBox(
              width: compact ? 14 : 16,
              height: compact ? 14 : 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: foreground,
              ),
            ),
            Gaps.w6,
          ] else if (icon != null) ...[
            Icon(icon, size: compact ? 16 : 18, color: foreground),
            Gaps.w6,
          ],
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: foreground,
                fontSize: compact ? 12 : 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? AppSpacing.s10 : AppSpacing.s12,
        vertical: verticalPadding,
      ),
      child: content,
    );
    final decoration = BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: border, width: AppBorders.widthThin),
    );

    if (!_isInteractive) {
      return Container(decoration: decoration, child: content);
    }

    return Semantics(
      onTap: effectiveOnTap,
      child: TouchArea(
        whole: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: minInteractiveSize,
            minHeight: minInteractiveSize,
          ),
          child: Center(
            widthFactor: 1,
            child: TouchTarget(
              child: PressInk(
                onTap: effectiveOnTap,
                decoration: decoration,
                canRequestFocus: true,
                enableFeedback: true,
                excludeFromSemantics: true,
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _foregroundColor(BuildContext context) {
    final colors = context.colors;
    if (!enabled) return colors.textLight;
    if (variant == AppChipVariant.destructive) return colors.danger;
    if (selected && variant == AppChipVariant.primary) {
      return context.primaryTint.text;
    }
    if (selected || variant == AppChipVariant.primary) return colors.primary;
    return colors.textSecondary;
  }

  Color _backgroundColor(BuildContext context) {
    final colors = context.colors;
    if (selected) {
      return switch (variant) {
        AppChipVariant.destructive => colors.dangerLight,
        AppChipVariant.primary => context.primaryTint.fill,
        AppChipVariant.neutral => colors.catBackground,
      };
    }
    return colors.surface;
  }

  Color _borderColor(AppColorsExtension colors) {
    if (!enabled) return colors.border;
    if (variant == AppChipVariant.destructive) return colors.danger;
    if (selected || variant == AppChipVariant.primary) return colors.primary;
    return colors.border;
  }
}
