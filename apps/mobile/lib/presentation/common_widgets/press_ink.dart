import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/press_mark.dart';

/// 누르는 동안 테마의 눌림 표시를 보이는 모양 안에 그리는 자리.
///
/// 표시는 [decoration]의 바탕 위, [child]의 글자와 아이콘 아래에 놓인다. 바탕을
/// [child]에 칠하면 표시가 그 밑에 가려지므로 여기에 넘긴다. 바깥에서 이미 칠한
/// 바탕이면 모서리만 넘긴다.
class PressInk extends StatelessWidget {
  const PressInk({
    super.key,
    this.onTap,
    this.onLongPress,
    this.margin = EdgeInsets.zero,
    this.decoration = const BoxDecoration(),
    this.over = false,
    this.canRequestFocus = false,
    this.enableFeedback = false,
    this.excludeFromSemantics = false,
    required this.child,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 함께 눌리지만 바탕과 표시는 그리지 않는 둘레.
  final EdgeInsets margin;
  final BoxDecoration decoration;

  /// 사진처럼 [child]가 칸을 다 덮으면 표시를 그 위에 얹는다.
  final bool over;

  /// 키보드로 옮겨 다니는 초점을 받는지.
  final bool canRequestFocus;

  /// 안드로이드에서 누를 때 소리가 나는지.
  final bool enableFeedback;

  /// 바깥에서 이미 누를 수 있다고 읽어 주면 여기서는 다시 알리지 않는다.
  final bool excludeFromSemantics;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (over) {
      return Semantics(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            child,
            Positioned.fill(
              child: _ink(PressMark.onPhoto, const SizedBox.expand()),
            ),
          ],
        ),
      );
    }
    final surface = decoration.color;
    final ink = _ink(
      surface == null ? null : PressMark.on(surface, Theme.of(context)),
      Padding(padding: margin.add(decoration.padding), child: child),
    );
    if (margin == EdgeInsets.zero) {
      return DecoratedBox(decoration: decoration, child: ink);
    }
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: Padding(
            padding: margin,
            child: DecoratedBox(decoration: decoration),
          ),
        ),
        ink,
      ],
    );
  }

  /// [mark]가 없으면 테마의 색으로 덮는다.
  Widget _ink(Color? mark, Widget child) => Material(
    type: MaterialType.transparency,
    child: _Ink(
      onTap: onTap,
      onLongPress: onLongPress,
      margin: margin,
      highlightColor: mark,
      borderRadius: decoration.borderRadius?.resolve(null),
      customBorder:
          decoration.shape == BoxShape.circle ? const CircleBorder() : null,
      canRequestFocus: canRequestFocus,
      enableFeedback: enableFeedback,
      excludeFromSemantics: over || excludeFromSemantics,
      child: child,
    ),
  );
}

class _Ink extends InkResponse {
  const _Ink({
    required this.margin,
    super.onTap,
    super.onLongPress,
    super.highlightColor,
    super.borderRadius,
    super.customBorder,
    super.canRequestFocus,
    super.enableFeedback,
    super.excludeFromSemantics,
    super.child,
  }) : super(containedInkWell: true, highlightShape: BoxShape.rectangle);

  final EdgeInsets margin;

  @override
  RectCallback getRectCallback(RenderBox referenceBox) =>
      () => margin.deflateRect(Offset.zero & referenceBox.size);
}
