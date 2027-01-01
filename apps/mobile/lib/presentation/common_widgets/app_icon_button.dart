import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:moyeo/core/theme/press_mark.dart';

import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_theme.dart';

enum AppIconButtonVariant { neutral, primary, destructive }

/// Shared icon-only button with accessible 44dp hit target and standardized
/// selected, disabled, destructive, and loading states.
class AppIconButton extends StatelessWidget {
  static const double minTouchTarget = 44;

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final String? semanticLabel;
  final AppIconButtonVariant variant;
  final bool selected;
  final bool enabled;
  final bool isLoading;
  final double iconSize;

  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.semanticLabel,
    this.variant = AppIconButtonVariant.neutral,
    this.selected = false,
    this.enabled = true,
    this.isLoading = false,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = _foregroundColor(context);
    final background = _backgroundColor(context);
    final border = _borderColor(colors);
    final effectiveOnPressed = enabled && !isLoading ? onPressed : null;

    Widget button = SizedBox.square(
      dimension: minTouchTarget,
      child: Material(
        color: background,
        shape: CircleBorder(
          side: BorderSide(color: border, width: AppBorders.widthThin),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          highlightColor: PressMark.on(background, Theme.of(context)),
          onTap:
              effectiveOnPressed == null
                  ? null
                  : () {
                    if (variant == AppIconButtonVariant.destructive) {
                      HapticFeedback.mediumImpact();
                    }
                    effectiveOnPressed();
                  },
          child: Center(
            child:
                isLoading
                    ? SizedBox.square(
                      dimension: iconSize,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      ),
                    )
                    : Icon(icon, size: iconSize, color: foreground),
          ),
        ),
      ),
    );

    final label = semanticLabel ?? tooltip;
    if (label != null) {
      button = Semantics(button: true, label: label, child: button);
    }
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }

  Color _foregroundColor(BuildContext context) {
    final colors = context.colors;
    if (!enabled) return colors.textLight;
    return switch (variant) {
      AppIconButtonVariant.destructive => colors.danger,
      AppIconButtonVariant.primary =>
        selected ? context.primaryTint.text : colors.primary,
      AppIconButtonVariant.neutral =>
        selected ? colors.primary : colors.textSecondary,
    };
  }

  Color _backgroundColor(BuildContext context) {
    final colors = context.colors;
    if (!selected) return colors.surface;
    return switch (variant) {
      AppIconButtonVariant.destructive => colors.dangerLight,
      AppIconButtonVariant.primary => context.primaryTint.fill,
      AppIconButtonVariant.neutral => colors.catBackground,
    };
  }

  Color _borderColor(AppColorsExtension colors) {
    if (!enabled) return colors.border;
    return switch (variant) {
      AppIconButtonVariant.destructive => colors.danger,
      AppIconButtonVariant.primary => colors.primary,
      AppIconButtonVariant.neutral => selected ? colors.primary : colors.border,
    };
  }
}
