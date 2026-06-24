// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_theme.dart';

/// 앱 브랜드 로고 락업. 인디고 그라데이션 둥근 사각형 심볼 +
/// 'moyeo' 워드마크. 스플래시·로그인 등 진입 화면에서 재사용한다.
class AppLogo extends StatelessWidget {
  /// 심볼(둥근 사각형) 한 변 크기.
  final double size;

  /// 'moyeo' 워드마크 표시 여부.
  final bool showWordmark;

  AppLogo({super.key, this.size = 88, this.showWordmark = true});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final gradientColors =
        isDark
            ? const [Color(0xFF7B6EF6), Color(0xFFA89EFF)]
            : const [Color(0xFF4F46E5), Color(0xFF7C73F0)];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradientColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(size * 0.28),
            boxShadow: [
              BoxShadow(
                color: gradientColors.first.withValues(alpha: 0.35),
                blurRadius: size * 0.3,
                offset: Offset(0, size * 0.12),
              ),
            ],
          ),
          child: Icon(
            Icons.flight_takeoff_rounded,
            size: size * 0.5,
            color: Colors.white,
          ),
        ),
        if (showWordmark) ...[
          SizedBox(height: size * 0.22),
          Text(
            'moyeo',
            style: TextStyle(
              fontSize: size * 0.34,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: colors.textPrimary,
            ),
          ),
        ],
      ],
    );
  }
}
