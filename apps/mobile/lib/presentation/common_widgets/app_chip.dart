import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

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
    final foreground = _foregroundColor(colors);
    final background = _backgroundColor(colors);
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
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: foreground,
              fontSize: compact ? 12 : 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    content = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? AppSpacing.s10 : AppSpacing.s12,
        vertical: verticalPadding,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: AppBorders.widthThin),
      ),
      child: content,
    );

    if (_isInteractive) {
      content = ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: minInteractiveSize,
          minHeight: minInteractiveSize,
        ),
        child: Center(child: content),
      );
    }

    if (!_isInteractive) return content;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: effectiveOnTap,
        child: content,
      ),
    );
  }

  Color _foregroundColor(AppColorsExtension colors) {
    if (!enabled) return colors.textLight;
    if (variant == AppChipVariant.destructive) return colors.danger;
    if (selected || variant == AppChipVariant.primary) return colors.primary;
    return colors.textSecondary;
  }

  Color _backgroundColor(AppColorsExtension colors) {
    if (selected) {
      return switch (variant) {
        AppChipVariant.destructive => colors.dangerLight,
        AppChipVariant.primary => colors.primaryLight,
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
