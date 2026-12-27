import 'package:flutter/widgets.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';

/// 탭의 바탕은 창 끝까지, 조작부는 가로 안전 영역과 본문 폭 안에 둔다.
class WorkspaceContent extends StatelessWidget {
  const WorkspaceContent({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: AdaptiveLayoutBuilder(
      builder:
          (context, metrics) => Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
              child: child,
            ),
          ),
    ),
  );
}
