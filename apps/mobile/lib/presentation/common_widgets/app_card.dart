// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

/// 공통 카드 컨테이너.
/// 라이트: 은은한 이중 그림자 / 다크: 밝은 surface 단계 + 보더로 깊이 표현.
/// 탭 가능한 카드는 [onTap]을 넘기면 ripple이 내장된다.
class AppCard extends StatelessWidget {
  static const double defaultRadius = 16;
  static const Color darkElevatedSurface = Color(0xFF1C1C21);
  static const Color _darkBorder = Color(0xFF2A2A38);

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  AppCard({
    super.key,
    required this.child,
    this.padding = AppSpacing.all20,
    this.margin,
    this.radius = defaultRadius,
    this.color,
    this.onTap,
    this.onLongPress,
  });

  /// 라이트 모드 전용 이중 그림자. 다크 모드는 그림자 대신 surface 명도+보더.
  static List<BoxShadow> shadows(bool isDark) =>
      isDark
          ? const []
          : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ];

  /// 카드의 배경, 모서리, 테두리, 그림자.
  static BoxDecoration decorationOf(
    BuildContext context, {
    double radius = defaultRadius,
    Color? color,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: color ?? (isDark ? darkElevatedSurface : context.colors.surface),
      borderRadius: BorderRadius.circular(radius),
      border: isDark ? Border.all(color: _darkBorder) : null,
      boxShadow: shadows(isDark),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget content = TouchArea(padding: padding, child: child);
    if (onTap == null && onLongPress == null) {
      // 안에 든 줄이나 버튼의 눌림 표시가 카드 바탕에 가려지지 않게 한다.
      // 줄이 모서리까지 닿는 카드에서는 표시도 카드의 모서리를 따른다.
      content = Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: padding.vertical <= radius ? Clip.antiAlias : Clip.none,
        child: content,
      );
    } else {
      content = PressInk(
        onTap: onTap,
        onLongPress: onLongPress,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius)),
        canRequestFocus: true,
        enableFeedback: true,
        child: content,
      );
    }

    return Container(
      margin: margin,
      decoration: decorationOf(context, radius: radius, color: color),
      child: content,
    );
  }
}
