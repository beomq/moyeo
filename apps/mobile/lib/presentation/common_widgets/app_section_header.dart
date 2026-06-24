// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

/// 공통 섹션 헤더 스타일.
enum AppSectionHeaderStyle {
  /// 기본: titleMedium + 굵게.
  title,

  /// 작은 캡션: bodySmall + secondary 색상.
  caption,

  /// 탭 형태: 13pt + primary/textSecondary + letterSpacing.
  tab,
}

/// 공통 섹션 헤더.
/// [title]과 optional [actionLabel]/[onAction]을 표준화한다.
class AppSectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;
  final AppSectionHeaderStyle style;
  final bool? isActive;

  AppSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.s20,
      vertical: AppSpacing.s12,
    ),
    this.style = AppSectionHeaderStyle.title,
    this.isActive,
  });

  TextStyle _textStyle(BuildContext context) {
    final colors = AppColors.of(context);
    switch (style) {
      case AppSectionHeaderStyle.title:
        return AppTextStyles.titleMedium.copyWith(fontWeight: FontWeight.bold);
      case AppSectionHeaderStyle.caption:
        return AppTextStyles.bodySmall.copyWith(
          fontWeight: FontWeight.bold,
          color: colors.textSecondary,
        );
      case AppSectionHeaderStyle.tab:
        return TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: isActive == true ? colors.primary : colors.textSecondary,
          letterSpacing: -0.2,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: _textStyle(context)),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                actionLabel!,
                style: AppTextStyles.bodySmall.copyWith(color: colors.primary),
              ),
            ),
        ],
      ),
    );
  }
}
