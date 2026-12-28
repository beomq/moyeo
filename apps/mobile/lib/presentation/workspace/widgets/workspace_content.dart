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

/// [WorkspaceContent]와 같은 자리에 놓이는, 스크롤에 바로 들어가는 본문.
class WorkspaceSliverContent extends StatelessWidget {
  const WorkspaceSliverContent({super.key, required this.sliver});

  final Widget sliver;

  @override
  Widget build(BuildContext context) => SliverSafeArea(
    top: false,
    bottom: false,
    sliver: SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final metrics = AdaptiveLayout.fromWidth(width);
        return SliverPadding(
          padding: EdgeInsets.symmetric(
            horizontal: (width - metrics.constrainedContentWidth) / 2,
          ),
          sliver: sliver,
        );
      },
    ),
  );
}
