import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/text_scale_policy.dart';

void main() {
  group('applyAppTextScale', () {
    testWidgets(
      'renders app text at the app scale when the system enlarges it',
      (tester) async {
        // Given
        late TextScaler observed;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.4)),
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

    testWidgets('preserves other media query values', (tester) async {
      // Given
      late double devicePixelRatio;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.8),
            devicePixelRatio: 3,
          ),
          child: Builder(
            builder: (context) {
              return applyAppTextScale(
                context,
                Builder(
                  builder: (inner) {
                    devicePixelRatio = MediaQuery.devicePixelRatioOf(inner);
                    return const SizedBox.shrink();
                  },
                ),
              );
            },
          ),
        ),
      );

      // Then
      expect(devicePixelRatio, 3);
    });
  });
}
