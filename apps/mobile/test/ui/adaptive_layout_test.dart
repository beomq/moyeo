import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';

void main() {
  group('AdaptiveLayout.fromWidth', () {
    test('classifies requested breakpoint widths conservatively', () {
      const cases = <({double width, AdaptiveWindowClass windowClass})>[
        (width: 320, windowClass: AdaptiveWindowClass.compact),
        (width: 390, windowClass: AdaptiveWindowClass.compact),
        (width: 600, windowClass: AdaptiveWindowClass.medium),
        (width: 673, windowClass: AdaptiveWindowClass.medium),
        (width: 768, windowClass: AdaptiveWindowClass.medium),
        (width: 1024, windowClass: AdaptiveWindowClass.expanded),
      ];

      for (final entry in cases) {
        expect(
          AdaptiveLayout.fromWidth(entry.width).windowClass,
          entry.windowClass,
          reason: 'width ${entry.width}',
        );
      }
    });

    test('exposes max widths and horizontal padding per width class', () {
      final compact = AdaptiveLayout.fromWidth(390);
      final medium = AdaptiveLayout.fromWidth(768);
      final expanded = AdaptiveLayout.fromWidth(1024);

      expect(compact.contentMaxWidth, 600);
      expect(compact.horizontalPadding, AppSpacing.screen);
      expect(compact.constrainedContentWidth, 390);
      expect(compact.paddedContentWidth, 358);

      expect(medium.contentMaxWidth, 720);
      expect(medium.horizontalPadding, AppSpacing.s24);
      expect(medium.constrainedContentWidth, 720);
      expect(medium.paddedContentWidth, 672);

      expect(expanded.contentMaxWidth, 960);
      expect(expanded.horizontalPadding, AppSpacing.s32);
      expect(expanded.constrainedContentWidth, 960);
      expect(expanded.paddedContentWidth, 896);
    });

    test('calculates grid columns from padded constrained content width', () {
      expect(AdaptiveLayout.fromWidth(320).gridColumns(), 1);
      expect(AdaptiveLayout.fromWidth(390).gridColumns(), 2);
      expect(AdaptiveLayout.fromWidth(600).gridColumns(), 3);
      expect(AdaptiveLayout.fromWidth(768).gridColumns(), 3);
      expect(AdaptiveLayout.fromWidth(1024).gridColumns(), 4);

      expect(AdaptiveLayout.fromWidth(1024).gridColumns(maxColumns: 3), 3);
    });

    test('keeps two-pane decisions opt-in at tablet-sized widths', () {
      expect(AdaptiveLayout.fromWidth(673).supportsTwoPane, isFalse);
      expect(AdaptiveLayout.fromWidth(768).supportsTwoPane, isTrue);
      expect(AdaptiveLayout.fromWidth(768).useTwoPane(minWidth: 900), isFalse);
    });
  });

  testWidgets('AdaptiveLayoutBuilder uses bounded LayoutBuilder width', (
    tester,
  ) async {
    late AdaptiveLayoutMetrics seen;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1024, 800)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 673,
              child: AdaptiveLayoutBuilder(
                builder: (context, metrics) {
                  seen = metrics;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      ),
    );

    expect(seen.width, 673);
    expect(seen.windowClass, AdaptiveWindowClass.medium);
    expect(seen.supportsTwoPane, isFalse);
  });

  testWidgets('AdaptiveLayout.of reads MediaQuery width', (tester) async {
    late AdaptiveLayoutMetrics seen;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1024, 800)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              seen = AdaptiveLayout.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(seen.width, 1024);
    expect(seen.windowClass, AdaptiveWindowClass.expanded);
  });
}
