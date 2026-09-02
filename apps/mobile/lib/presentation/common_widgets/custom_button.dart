// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';

enum ButtonType { primary, outlined, destructive, kakao, google, apple }

enum ButtonSize {
  large(height: 52, fontSize: 16),
  medium(height: 44, fontSize: 15),
  small(height: 44, fontSize: 13);

  final double height;
  final double fontSize;

  const ButtonSize({required this.height, required this.fontSize});
}

class CustomButton extends StatelessWidget {
  static const Color _disabledBgLight = Color(0xFFE5E7EB);
  static const Color _disabledFgLight = Color(0xFF9CA3AF);
  static const Color _disabledBgDark = Color(0xFF1E1E24);
  static const Color _disabledFgDark = Color(0xFF6B6B80);

  final String text;
  final VoidCallback onPressed;
  final ButtonType type;
  final IconData? icon;
  final ButtonSize size;
  final bool isLoading;
  final bool enabled;

  /// true면 가로 꽉 채움(폼 하단 CTA), false면 내용 크기.
  final bool expand;

  CustomButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.size = ButtonSize.large,
    this.isLoading = false,
    this.enabled = true,
    this.expand = true,
  }) : type = ButtonType.primary;

  CustomButton.outlined({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.size = ButtonSize.large,
    this.isLoading = false,
    this.enabled = true,
    this.expand = true,
  }) : type = ButtonType.outlined;

  CustomButton.destructive({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.size = ButtonSize.large,
    this.isLoading = false,
    this.enabled = true,
    this.expand = true,
  }) : type = ButtonType.destructive;

  CustomButton.kakao({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.size = ButtonSize.large,
    this.isLoading = false,
    this.enabled = true,
    this.expand = true,
  }) : type = ButtonType.kakao;

  CustomButton.google({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.size = ButtonSize.large,
    this.isLoading = false,
    this.enabled = true,
    this.expand = true,
  }) : type = ButtonType.google;

  CustomButton.apple({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.size = ButtonSize.large,
    this.isLoading = false,
    this.enabled = true,
    this.expand = true,
  }) : type = ButtonType.apple;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Color backgroundColor;
    Color foregroundColor;
    BorderSide? borderSide;
    Widget? iconWidget;

    switch (type) {
      case ButtonType.primary:
        backgroundColor = colors.primary;
        foregroundColor = Colors.white;
        if (icon != null) iconWidget = Icon(icon, size: 20);
        break;
      case ButtonType.outlined:
        backgroundColor = Colors.transparent;
        foregroundColor = colors.textPrimary;
        borderSide = BorderSide(color: colors.border);
        if (icon != null) {
          iconWidget = Icon(icon, size: 20, color: colors.textPrimary);
        }
        break;
      case ButtonType.destructive:
        backgroundColor = colors.danger;
        foregroundColor = Colors.white;
        if (icon != null) iconWidget = Icon(icon, size: 20);
        break;
      case ButtonType.kakao:
        backgroundColor = AppColors.kakaoYellow;
        foregroundColor = AppColors.kakaoText;
        iconWidget = const SizedBox(
          key: Key('kakao-brand-mark'),
          width: 18,
          height: 18,
          child: CustomPaint(painter: _KakaoBrandMarkPainter()),
        );
        break;
      case ButtonType.google:
        backgroundColor =
            isDark ? const Color(0xFF131314) : const Color(0xFFFFFFFF);
        foregroundColor =
            isDark ? const Color(0xFFE3E3E3) : const Color(0xFF1F1F1F);
        borderSide = BorderSide(
          color:
              isDark ? const Color(0xFF8E918F) : const Color(0xFF747775),
        );
        iconWidget = const SizedBox(
          key: Key('google-brand-mark'),
          width: 18,
          height: 18,
          child: CustomPaint(painter: _GoogleBrandMarkPainter()),
        );
        break;
      case ButtonType.apple:
        backgroundColor = isDark ? Colors.white : Colors.black;
        foregroundColor = isDark ? Colors.black : Colors.white;
        iconWidget = SizedBox(
          key: const Key('apple-brand-mark'),
          width: 18,
          height: 20,
          child: CustomPaint(
            painter: AppleLogoPainter(color: foregroundColor),
          ),
        );
        break;
    }

    final disabledBg = isDark ? _disabledBgDark : _disabledBgLight;
    final disabledFg = isDark ? _disabledFgDark : _disabledFgLight;
    final effectiveOnPressed = (enabled && !isLoading) ? onPressed : null;

    final Widget content =
        isLoading
            ? SizedBox(
              width: size.fontSize + 4,
              height: size.fontSize + 4,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: enabled ? foregroundColor : disabledFg,
              ),
            )
            : Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (iconWidget != null) ...[iconWidget, Gaps.w8],
                Text(
                  text,
                  style: TextStyle(
                    fontSize: size.fontSize,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppDecorations.radiusMedium),
    );
    final padding = EdgeInsets.symmetric(
      horizontal: size.height >= 52 ? AppSpacing.s24 : AppSpacing.s16,
    );

    final Widget button;
    if (type == ButtonType.outlined || type == ButtonType.google) {
      button = OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor:
              backgroundColor == Colors.transparent ? null : backgroundColor,
          foregroundColor: foregroundColor,
          disabledForegroundColor: disabledFg,
          side: enabled ? borderSide : BorderSide(color: disabledBg),
          padding: padding,
          shape: shape,
        ),
        onPressed: effectiveOnPressed,
        child: content,
      );
    } else {
      button = ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          disabledBackgroundColor: disabledBg,
          disabledForegroundColor: disabledFg,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: padding,
          shape: shape,
        ),
        onPressed: effectiveOnPressed,
        child: content,
      );
    }

    return SizedBox(
      height: size.height,
      width: expand ? double.infinity : null,
      child: button,
    );
  }
}

class _KakaoBrandMarkPainter extends CustomPainter {
  const _KakaoBrandMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bubble =
        Path()
          ..addOval(
            Rect.fromLTWH(
              size.width * 0.05,
              size.height * 0.08,
              size.width * 0.9,
              size.height * 0.7,
            ),
          )
          ..moveTo(size.width * 0.28, size.height * 0.68)
          ..lineTo(size.width * 0.18, size.height * 0.95)
          ..lineTo(size.width * 0.48, size.height * 0.76)
          ..close();
    canvas.drawPath(
      bubble,
      Paint()
        ..color = AppColors.kakaoText
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _KakaoBrandMarkPainter oldDelegate) => false;
}

class _GoogleBrandMarkPainter extends CustomPainter {
  const _GoogleBrandMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      size.width * 0.12,
      size.height * 0.12,
      size.width * 0.76,
      size.height * 0.76,
    );
    final strokeWidth = size.width * 0.19;
    void arc(Color color, double start, double sweep) {
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.butt,
      );
    }

    arc(const Color(0xFF4285F4), -0.72, 1.55);
    arc(const Color(0xFF34A853), 0.83, 1.1);
    arc(const Color(0xFFFBBC05), 1.93, 0.95);
    arc(const Color(0xFFEA4335), 2.88, 1.68);
    canvas.drawLine(
      Offset(size.width * 0.52, size.height * 0.5),
      Offset(size.width * 0.92, size.height * 0.5),
      Paint()
        ..color = const Color(0xFF4285F4)
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.square,
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleBrandMarkPainter oldDelegate) => false;
}
