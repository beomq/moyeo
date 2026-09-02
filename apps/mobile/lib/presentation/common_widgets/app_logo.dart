// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';

/// 웹·스토어와 동일한 공식 Moyeo 워드마크를 스플래시·로그인 등
/// 진입 화면에서 재사용한다.
class AppLogo extends StatelessWidget {
  /// 워드마크 기준 높이.
  final double size;

  /// false면 좁은 영역에 맞춘 축소 워드마크를 표시한다.
  final bool showWordmark;

  AppLogo({super.key, this.size = 88, this.showWordmark = true});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * (showWordmark ? 2.9 : 1.8),
      height: size,
      child: Image.asset(
        'assets/brand/moyeo_wordmark.png',
        key: const Key('moyeo-official-wordmark'),
        fit: BoxFit.contain,
      ),
    );
  }
}
