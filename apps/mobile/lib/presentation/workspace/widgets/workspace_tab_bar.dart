import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_text_extent.dart';

class WorkspaceTabBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  const WorkspaceTabBar({
    super.key,
    required this.selectedIndex,
    required this.onTabSelected,
  });

  static const List<String> _tabs = ['홈', '일정', '경비', '사진', '위시리스트'];
  static const double _dividerWidth = 0.5;

  /// [width]에 놓인 탭바의 높이. 탭은 폭을 똑같이 나누므로 글자가 커져 라벨이
  /// 줄바꿈되면 그만큼 높아진다. 선택된 탭의 굵기(가장 넓다)로 잰다.
  static double heightFor(BuildContext context, double width) {
    final label = [
      for (final tab in _tabs)
        textExtent(
          context,
          tab,
          const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          maxWidth: (width - AppSpacing.s16) / _tabs.length,
        ).height,
    ].reduce(math.max);
    return AppSpacing.v12.vertical +
        label +
        AppBorders.widthThick +
        _dividerWidth;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.border, width: _dividerWidth),
        ),
      ),
      child: Row(
        children: List.generate(_tabs.length, (index) {
          final isSelected = selectedIndex == index;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTabSelected(index),
              child: Container(
                padding: AppSpacing.v12,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color:
                          isSelected ? colors.primary : Colors.transparent,
                      width: AppBorders.widthThick,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  _tabs[index],
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color:
                        isSelected ? colors.primary : colors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
