import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';

/// 아바타를 겹쳐서 표시하는 공통 위젯.
/// [items]의 앞쪽 [maxVisible]개만 보여주고, 나머지는 '+N' 배지로 표시한다.
class AppAvatarStack extends StatelessWidget {
  final List<AppAvatarItem> items;
  final int maxVisible;
  final double radius;
  final double overlap;
  final double? badgeSize;
  final TextStyle? badgeTextStyle;
  final Color? badgeBackgroundColor;
  final Color? badgeTextColor;
  final double? borderWidth;
  final Color? borderColor;

  const AppAvatarStack({
    super.key,
    required this.items,
    this.maxVisible = 3,
    this.radius = 13,
    this.overlap = 10,
    this.badgeSize,
    this.badgeTextStyle,
    this.badgeBackgroundColor,
    this.badgeTextColor,
    this.borderWidth,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final visibleItems = items.take(maxVisible).toList();
    final remaining = items.length - maxVisible;
    final diameter = radius * 2;
    final totalWidth =
        diameter +
        ((visibleItems.length - 1) * (diameter - overlap)) +
        (remaining > 0 ? (badgeSize ?? diameter) - overlap : 0);

    return SizedBox(
      width: totalWidth,
      height: diameter,
      child: Stack(
        children: [
          for (var i = 0; i < visibleItems.length; i++) ...[
            Positioned(
              left: i * (diameter - overlap),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: borderColor ?? Colors.white,
                    width: borderWidth ?? 1.5,
                  ),
                ),
                child: AppAvatar(
                  avatarUrl: visibleItems[i].avatarUrl,
                  name: visibleItems[i].name,
                  radius: radius,
                ),
              ),
            ),
          ],
          if (remaining > 0)
            Positioned(
              left: visibleItems.length * (diameter - overlap),
              child: Container(
                width: badgeSize ?? diameter,
                height: badgeSize ?? diameter,
                decoration: BoxDecoration(
                  color: badgeBackgroundColor ?? Colors.grey.shade700,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: borderColor ?? Colors.white,
                    width: borderWidth ?? 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  '+$remaining',
                  style:
                      badgeTextStyle ??
                      AppTextStyles.caption.copyWith(
                        fontSize: radius * 0.55,
                        fontWeight: FontWeight.bold,
                        color: badgeTextColor ?? Colors.white,
                      ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AppAvatarItem {
  final String? avatarUrl;
  final String name;

  const AppAvatarItem({this.avatarUrl, required this.name});
}
