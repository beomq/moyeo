// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:moyeo/core/util/avatar_helper.dart';

/// 공통 아바타 위젯.
/// [avatarUrl]이 유효하면 네트워크 이미지를, 그렇지 않으면 [name] 첫 글자를 표시한다.
class AppAvatar extends StatelessWidget {
  final String? avatarUrl;
  final String name;
  final double radius;
  final Color? backgroundColor;
  final TextStyle? textStyle;

  AppAvatar({
    super.key,
    this.avatarUrl,
    required this.name,
    this.radius = 20,
    this.backgroundColor,
    this.textStyle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final resolvedUrl = getAvatarUrl(avatarUrl);
    final hasImage = resolvedUrl.isNotEmpty;
    final fallback = name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'U';

    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor ?? colors.primary.withAlpha(30),
      backgroundImage:
          hasImage
              ? AppNetworkImage.circleAvatarProvider(
                imageUrl: resolvedUrl,
                radius: radius,
              )
              : null,
      child:
          hasImage
              ? null
              : Text(
                fallback,
                style:
                    textStyle ??
                    AppTextStyles.caption.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.bold,
                    ),
              ),
    );
  }
}
