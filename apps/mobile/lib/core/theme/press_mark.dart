import 'package:flutter/material.dart';

/// 누르는 동안 바탕 위에 덮는 색. 앱의 모든 누름 표시가 여기서 색을 고른다.
abstract final class PressMark {
  static final Color onLight = const Color(0xFF4F46E5).withValues(alpha: .10);
  static final Color onDark = const Color(0xFFA89EFF).withValues(alpha: .14);

  /// 보라나 빨강처럼 진한 바탕 위.
  static final Color onStrong = Colors.white.withValues(alpha: .22);
  static final Color onPhoto = Colors.black.withValues(alpha: .22);

  /// 줄이 대신 반응하는 네모, 동그라미, 스위치.
  static const none = WidgetStatePropertyAll<Color>(Colors.transparent);

  /// 화면과 카드의 바탕 위.
  static Color plain(Brightness brightness) =>
      brightness == Brightness.dark ? onDark : onLight;

  /// [surface]로 칠한 바탕 위. 비치는 색은 카드에 얹힌 것으로 본다.
  static Color on(Color surface, ThemeData theme) {
    // 사진 위의 글자를 받치는 검정은 비쳐도 진한 바탕이다.
    if (surface.a > 0 && surface.withValues(alpha: 1) == Colors.black) {
      return onStrong;
    }
    final light =
        Color.alphaBlend(surface, theme.colorScheme.surface).computeLuminance();
    if (light > .34) return onLight;
    return theme.brightness == Brightness.dark && light < .05
        ? onDark
        : onStrong;
  }

  /// 누르는 동안만 [mark]로 덮고, 나머지 상태는 [rest]를 따른다.
  static WidgetStateProperty<Color?> overlay(
    Color mark, [
    WidgetStateProperty<Color?>? rest,
  ]) => WidgetStateProperty.resolveWith(
    (states) =>
        states.contains(WidgetState.pressed) ? mark : rest?.resolve(states),
  );
}

extension PressMarkStyle on ButtonStyle {
  ButtonStyle pressedWith(Color mark) =>
      copyWith(overlayColor: PressMark.overlay(mark, overlayColor));

  /// 글자색을 따로 정한 버튼은 Flutter가 그 색으로 누름 색을 새로 만든다. 그것을
  /// 앱의 색으로 되돌린다. 흰 글자는 진한 바탕이나 사진 위에 놓인 것이다.
  ButtonStyle withPressMark(BuildContext context) {
    final theme = Theme.of(context);
    final surface = backgroundColor?.resolve(const {});
    return pressedWith(
      foregroundColor?.resolve(const {}) == Colors.white
          ? PressMark.onStrong
          : surface == null
          ? PressMark.plain(theme.brightness)
          : PressMark.on(surface, theme),
    );
  }
}

/// 누름 색을 따로 받지 않는 진한 버튼(떠 있는 버튼)을 감싼다.
class StrongPressMark extends StatelessWidget {
  const StrongPressMark({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(highlightColor: PressMark.onStrong),
    child: child,
  );
}
