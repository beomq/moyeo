import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';

class WorkspaceAddRow extends StatelessWidget {
  const WorkspaceAddRow({super.key, required this.label, required this.onAdd});

  final String label;
  static const height = 44.0;
  static const verticalPadding = AppSpacing.s4;
  static const extent = height + 2 * verticalPadding;

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => WorkspaceContent(
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: verticalPadding,
        ),
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: Semantics(
            button: true,
            child: PressInk(
              onTap: onAdd,
              canRequestFocus: true,
              enableFeedback: true,
              decoration: BoxDecoration(
                color: context.colors.buttonBackground,
                borderRadius: AppDecorations.borderMedium,
              ),
              child: SizedBox(
                height: height,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.add, color: Colors.white, size: 20),
                    Gaps.w8,
                    Text(
                      label,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
