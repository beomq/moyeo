import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';

/// 안에 든 [TouchTarget]의 둘레 44×44에 닿은 손을 그 버튼에 넘겨주는 여백.
///
/// 부모 밖으로 나간 자식은 그려져도 눌리지 않아서, 버튼 둘레의 빈 곳을 가진
/// 쪽이 손을 먼저 받는다. 버튼의 크기와 자리는 바뀌지 않는다. 44×44가 이 칸을
/// 벗어나면 안쪽으로 옮긴다. 그 자리의 다른 버튼이나 입력칸이 스스로 받는
/// 손은 넘기지 않고, 가운데를 눌러도 반응하지 않는 버튼에는 넘기지 않는다.
class TouchArea extends Padding {
  const TouchArea({
    super.key,
    super.padding = EdgeInsets.zero,
    this.whole = false,
    super.child,
  });

  /// 44×44를 넘더라도 이 칸 어디에 닿든 버튼에 넘긴다.
  final bool whole;

  @override
  RenderPadding createRenderObject(BuildContext context) => _RenderTouchArea(
    padding: padding,
    textDirection: Directionality.maybeOf(context),
    whole: whole,
  );

  @override
  void updateRenderObject(BuildContext context, RenderPadding renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderTouchArea).whole = whole;
  }
}

/// 보이는 크기는 그대로 두고 [TouchArea] 안에서 44×44까지 눌리는 버튼.
class TouchTarget extends SingleChildRenderObjectWidget {
  const TouchTarget({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTouchTarget();
}

class _RenderTouchArea extends RenderPadding {
  _RenderTouchArea({
    required super.padding,
    super.textDirection,
    required this.whole,
  });

  bool whole;

  final _targets = <_RenderTouchTarget>{};

  Rect _reach(Rect box) {
    if (whole) return Offset.zero & size;
    const side = AppIconButton.minTouchTarget;
    final reach = Rect.fromCenter(
      center: box.center,
      width: max(box.width, side),
      height: max(box.height, side),
    );
    return reach.translate(
      max(0, -reach.left) + min(0, size.width - reach.right),
      max(0, -reach.top) + min(0, size.height - reach.bottom),
    );
  }

  /// [position]까지 닿는 버튼 가운데 가장 가까운 것과 그 중심.
  (_RenderTouchTarget, Offset)? _nearest(Offset position) {
    (_RenderTouchTarget, Offset)? nearest;
    var shortest = double.infinity;
    for (final target in _targets) {
      final box = MatrixUtils.transformRect(
        target.getTransformTo(this),
        Offset.zero & target.size,
      );
      if (!_reach(box).contains(position)) continue;
      final edge = Offset(
        position.dx.clamp(box.left, box.right),
        position.dy.clamp(box.top, box.bottom),
      );
      final distance = (position - edge).distanceSquared;
      if (distance < shortest) {
        (nearest, shortest) = ((target, box.center), distance);
      }
    }
    return nearest;
  }

  /// [position]을 눌렀을 때 손을 받는 것들.
  Iterable<RenderPointerListener> _takers(Offset position) {
    final hit = BoxHitTestResult();
    super.hitTestChildren(hit, position: position);
    return hit.path
        .map((entry) => entry.target)
        .whereType<RenderPointerListener>()
        .where((taker) => taker.onPointerDown != null);
  }

  static bool _contains(RenderObject outer, RenderObject inner) {
    for (RenderObject? node = inner; node != null; node = node.parent) {
      if (identical(node, outer)) return true;
    }
    return false;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_nearest(position) case (final target, final center)
        // 버튼을 감싼 목록이나 카드는 스스로 받는 이웃이 아니다.
        when _takers(position).every((taker) => _contains(taker, target)) &&
            _takers(center).any((taker) => _contains(target, taker))) {
      return result.addWithPaintOffset(
        offset: position - center,
        position: position,
        hitTest:
            (result, center) => super.hitTestChildren(result, position: center),
      );
    }
    return super.hitTestChildren(result, position: position);
  }
}

class _RenderTouchTarget extends RenderProxyBox {
  late _RenderTouchArea _area;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    RenderObject? ancestor = parent;
    while (ancestor is! _RenderTouchArea) {
      ancestor = ancestor!.parent;
    }
    _area = ancestor.._targets.add(this);
  }

  @override
  void detach() {
    _area._targets.remove(this);
    super.detach();
  }
}
