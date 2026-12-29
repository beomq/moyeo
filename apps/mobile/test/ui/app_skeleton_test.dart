import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_skeleton.dart';

import 'press_fixture.dart';

void main() {
  for (final (name, features) in [
    ('아이폰의 동작 줄이기', const FakeAccessibilityFeatures(reduceMotion: true)),
    (
      '안드로이드의 애니메이션 삭제',
      const FakeAccessibilityFeatures(disableAnimations: true),
    ),
  ]) {
    testWidgets('$name를 켰다 꺼도 떠 있는 뼈대가 바로 멈추고 다시 흐른다', (tester) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      expect(await _moved(tester), isTrue);
      final skeleton = tester.state(find.byType(AppSkeleton));

      dispatcher.accessibilityFeaturesTestValue = features;
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(await _pixelsChanged(tester), isFalse);

      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      await tester.pump();
      expect(tester.state(find.byType(AppSkeleton)), same(skeleton));
      expect(await _pixelsChanged(tester), isTrue);
    });

    testWidgets('$name를 켜면 뼈대의 빛이 멈춘다', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      expect(await _moved(tester), isFalse);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('평소에는 뼈대에 빛이 흐른다', (tester) async {
    expect(await _moved(tester), isTrue);
  });
}

/// 빛이 한 번 지나는 1.5초 동안 그림이 달라지는지.
Future<bool> _moved(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme,
      home: const Scaffold(
        body: Center(child: AppSkeleton(width: 200, height: 40)),
      ),
    ),
  );
  return _pixelsChanged(tester);
}

Future<bool> _pixelsChanged(WidgetTester tester) async {
  final first = await Frame.of(tester);
  var moved = false;
  for (var turn = 0; turn < 5; turn++) {
    await tester.pump(const Duration(milliseconds: 300));
    moved = moved || first.changed(await Frame.of(tester)).isNotEmpty;
  }
  return moved;
}
