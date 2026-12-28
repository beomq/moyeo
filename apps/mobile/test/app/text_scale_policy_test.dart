import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/text_scale_policy.dart';

void main() {
  group('applyAppTextScale', () {
    testWidgets(
      'follows system text changes up to 120% without remounting content',
      (tester) async {
        final system = ValueNotifier<TextScaler>(TextScaler.noScaling);
        addTearDown(system.dispose);
        late TextScaler observed;
        final content = Builder(
          builder: (context) {
            observed = MediaQuery.textScalerOf(context);
            return const SizedBox.shrink();
          },
        );
        final page = Builder(
          builder:
              (context) => MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: content,
              ),
        );
        await tester.pumpWidget(
          ValueListenableBuilder<TextScaler>(
            valueListenable: system,
            builder:
                (context, scaler, child) => MediaQuery(
                  data: MediaQueryData(textScaler: scaler),
                  child: child!,
                ),
            child: Builder(
              builder: (context) => applyAppTextScale(context, page),
            ),
          ),
        );

        final mounted = tester.element(find.byWidget(content));
        expect(observed.scale(10), 10);

        system.value = const TextScaler.linear(1.1);
        await tester.pump();
        expect(observed.scale(10), 11);

        system.value = const TextScaler.linear(1.2);
        await tester.pump();
        expect(observed.scale(10), 12);

        system.value = const TextScaler.linear(2.4);
        await tester.pump();
        expect(observed.scale(10), 12);
        expect(observed.scale(30), 36);

        system.value = const _NonlinearTextScaler();
        await tester.pump();
        expect(observed.scale(10), 12);
        expect(observed.scale(30), 33);

        system.value = TextScaler.noScaling;
        await tester.pump();
        expect(observed.scale(10), 10);
        expect(tester.element(find.byWidget(content)), same(mounted));
      },
    );

    testWidgets('keeps app text fixed when the system shrinks it', (
      tester,
    ) async {
      // Given
      late TextScaler observed;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(0.5)),
          child: Builder(
            builder: (context) {
              return applyAppTextScale(
                context,
                Builder(
                  builder: (inner) {
                    observed = MediaQuery.textScalerOf(inner);
                    return const SizedBox.shrink();
                  },
                ),
              );
            },
          ),
        ),
      );

      // Then
      expect(observed.scale(10), 10);
    });

    testWidgets('lets a widget hold its own text at 100% on a device', (
      tester,
    ) async {
      // The scaler of a device, unlike TextScaler.linear, keeps nested ranges.
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final system in [0.8, 1.0, 1.15, 2.4]) {
        tester.platformDispatcher.textScaleFactorTestValue = system;
        late TextScaler held;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => applyAppTextScale(context, child!),
            home: Scaffold(
              body: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1,
                child: Builder(
                  builder: (context) {
                    held = MediaQuery.textScalerOf(context);
                    return const SizedBox.shrink();
                  },
                ),
              ),
              bottomNavigationBar: BottomNavigationBar(
                items: const [
                  BottomNavigationBarItem(icon: Icon(Icons.map), label: '여행'),
                  BottomNavigationBarItem(icon: Icon(Icons.person), label: '나'),
                ],
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$system');
        expect(find.text('여행'), findsOneWidget, reason: '$system');
        expect(held.scale(10), 10, reason: '$system');
      }
    });

    testWidgets('preserves other media query values', (tester) async {
      // Given
      late MediaQueryData observed;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.8),
            devicePixelRatio: 3,
            boldText: true,
            accessibleNavigation: true,
            padding: EdgeInsets.only(top: 47, right: 84),
            viewInsets: EdgeInsets.only(bottom: 302),
            letterSpacingOverride: 1.5,
          ),
          child: Builder(
            builder: (context) {
              return applyAppTextScale(
                context,
                Builder(
                  builder: (inner) {
                    observed = MediaQuery.of(inner);
                    return const SizedBox.shrink();
                  },
                ),
              );
            },
          ),
        ),
      );

      // Then
      expect(observed.devicePixelRatio, 3);
      expect(observed.boldText, isTrue);
      expect(observed.accessibleNavigation, isTrue);
      expect(observed.padding, const EdgeInsets.only(top: 47, right: 84));
      expect(observed.viewInsets.bottom, 302);
      expect(observed.letterSpacingOverride, 1.5);
    });
  });
}

class _NonlinearTextScaler extends TextScaler {
  const _NonlinearTextScaler();

  @override
  double get textScaleFactor => 1.3;

  @override
  double scale(double fontSize) =>
      fontSize <= 10 ? fontSize * 1.3 : fontSize + 3;
}
