import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moyeo/core/theme/app_spacing.dart';

enum AdaptiveWindowClass { compact, medium, expanded }

class AdaptiveLayoutMetrics {
  const AdaptiveLayoutMetrics._({
    required this.width,
    required this.windowClass,
  });

  static const double mediumBreakpoint = 600;
  static const double expandedBreakpoint = 1024;

  static const double compactContentMaxWidth = 600;
  static const double mediumContentMaxWidth = 720;
  static const double expandedContentMaxWidth = 960;

  final double width;
  final AdaptiveWindowClass windowClass;

  bool get isCompact => windowClass == AdaptiveWindowClass.compact;

  bool get isMedium => windowClass == AdaptiveWindowClass.medium;

  bool get isExpanded => windowClass == AdaptiveWindowClass.expanded;

  bool get supportsTwoPane => width >= 768;

  double get horizontalPadding => switch (windowClass) {
    AdaptiveWindowClass.compact => AppSpacing.screen,
    AdaptiveWindowClass.medium => AppSpacing.s24,
    AdaptiveWindowClass.expanded => AppSpacing.s32,
  };

  double get contentMaxWidth => switch (windowClass) {
    AdaptiveWindowClass.compact => compactContentMaxWidth,
    AdaptiveWindowClass.medium => mediumContentMaxWidth,
    AdaptiveWindowClass.expanded => expandedContentMaxWidth,
  };

  double get constrainedContentWidth => math.min(width, contentMaxWidth);

  double get paddedContentWidth =>
      math.max(0, constrainedContentWidth - (horizontalPadding * 2));

  int gridColumns({
    double minColumnWidth = 160,
    double spacing = AppSpacing.s16,
    int maxColumns = 4,
  }) {
    assert(minColumnWidth > 0);
    assert(spacing >= 0);
    assert(maxColumns > 0);

    final rawColumns =
        ((paddedContentWidth + spacing) / (minColumnWidth + spacing)).floor();
    return rawColumns.clamp(1, maxColumns).toInt();
  }

  bool useTwoPane({double minWidth = 768}) {
    assert(minWidth > 0);
    return width >= minWidth;
  }
}

class AdaptiveLayout {
  const AdaptiveLayout._();

  static AdaptiveLayoutMetrics of(BuildContext context) {
    return fromWidth(MediaQuery.sizeOf(context).width);
  }

  static AdaptiveLayoutMetrics fromWidth(double width) {
    final windowClass = switch (width) {
      >= AdaptiveLayoutMetrics.expandedBreakpoint =>
        AdaptiveWindowClass.expanded,
      >= AdaptiveLayoutMetrics.mediumBreakpoint => AdaptiveWindowClass.medium,
      _ => AdaptiveWindowClass.compact,
    };

    return AdaptiveLayoutMetrics._(width: width, windowClass: windowClass);
  }
}

typedef AdaptiveLayoutWidgetBuilder =
    Widget Function(BuildContext context, AdaptiveLayoutMetrics metrics);

class AdaptiveLayoutBuilder extends StatelessWidget {
  const AdaptiveLayoutBuilder({required this.builder, super.key});

  final AdaptiveLayoutWidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mediaWidth = MediaQuery.sizeOf(context).width;
        final width =
            constraints.hasBoundedWidth
                ? math.min(constraints.maxWidth, mediaWidth)
                : mediaWidth;

        return builder(context, AdaptiveLayout.fromWidth(width));
      },
    );
  }
}
