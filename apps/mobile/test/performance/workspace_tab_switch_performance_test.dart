import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Workspace tab switch performance', () {
    testWidgets('IndexedStack tab toggle settles within threshold', (
      WidgetTester tester,
    ) async {
      // TripWorkspaceScreen uses an IndexedStack to switch tab contents.
      // This test exercises the same pattern with a minimal, deterministic
      // widget tree so pump duration can be measured without network or
      // repository dependencies.
      final stopwatch = Stopwatch();
      int selectedIndex = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              home: Scaffold(
                body: IndexedStack(
                  index: selectedIndex,
                  children: const [
                    ColoredBox(color: Colors.red),
                    ColoredBox(color: Colors.green),
                    ColoredBox(color: Colors.blue),
                  ],
                ),
                floatingActionButton: FloatingActionButton(
                  onPressed: () {
                    setState(() {
                      selectedIndex = (selectedIndex + 1) % 3;
                    });
                  },
                  child: const Icon(Icons.navigate_next),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      stopwatch.start();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      stopwatch.stop();

      expect(
        stopwatch.elapsed,
        lessThan(const Duration(seconds: 1)),
        reason: 'IndexedStack tab switch should settle in less than 1 second.',
      );
    });
  });
}
