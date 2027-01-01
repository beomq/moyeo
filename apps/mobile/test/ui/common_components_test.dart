import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';

void main() {
  testWidgets('CustomButton exposes destructive and loading states', (
    tester,
  ) async {
    var pressed = 0;

    await tester.pumpComponent(
      CustomButton.destructive(
        key: const Key('destructive-button'),
        text: '삭제',
        icon: Icons.delete_outline,
        size: ButtonSize.small,
        isLoading: true,
        expand: false,
        onPressed: () => pressed++,
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('destructive-button'))).height,
      44,
    );

    await tester.tap(find.byKey(const Key('destructive-button')));
    expect(pressed, 0);
  });

  testWidgets('AppChip supports selected, destructive, compact, and disabled', (
    tester,
  ) async {
    var selectedTaps = 0;
    var disabledTaps = 0;

    await tester.pumpComponent(
      Wrap(
        children: [
          AppChip(
            key: const Key('selected-chip'),
            label: '선택됨',
            icon: Icons.check,
            selected: true,
            compact: true,
            onTap: () => selectedTaps++,
          ),
          AppChip(
            key: const Key('disabled-chip'),
            label: '삭제',
            variant: AppChipVariant.destructive,
            enabled: false,
            onTap: () => disabledTaps++,
          ),
        ],
      ),
    );

    expect(find.text('선택됨'), findsOneWidget);
    expect(find.text('삭제'), findsOneWidget);
    final selected = tester.getRect(find.byKey(const Key('selected-chip')));
    final disabled = tester.getRect(find.byKey(const Key('disabled-chip')));
    expect(selected.height, 44);
    expect(disabled.top, selected.top);
    expect(disabled.left, greaterThanOrEqualTo(selected.right));

    await tester.tap(find.byKey(const Key('selected-chip')));
    await tester.tap(find.byKey(const Key('disabled-chip')));

    expect(selectedTaps, 1);
    expect(disabledTaps, 0);
  });

  testWidgets('좁은 자리에서 긴 칩은 글을 줄바꿈하고 끝까지 누를 수 있다', (tester) async {
    var taps = 0;
    const label = '여행 일정과 같은 날짜로 설정';
    await tester.pumpComponent(
      SizedBox(
        width: 120,
        child: Wrap(
          children: [
            AppChip(label: label, icon: Icons.check, onTap: () => taps++),
          ],
        ),
      ),
    );

    final chip = tester.getRect(find.byType(AppChip));
    expect(chip.width, lessThanOrEqualTo(120));
    expect(tester.getRect(find.text(label)).right, lessThan(chip.right));
    await tester.tapAt(chip.bottomRight - const Offset(2, 2));
    expect(taps, 1);
  });

  testWidgets(
    'AppIconButton keeps icon-only controls accessible and disabled',
    (tester) async {
      var pressed = 0;

      await tester.pumpComponent(
        Row(
          children: [
            AppIconButton(
              key: const Key('primary-icon-button'),
              icon: Icons.edit,
              tooltip: '수정',
              variant: AppIconButtonVariant.primary,
              selected: true,
              onPressed: () => pressed++,
            ),
            AppIconButton(
              key: const Key('loading-icon-button'),
              icon: Icons.delete_outline,
              semanticLabel: '삭제 중',
              variant: AppIconButtonVariant.destructive,
              isLoading: true,
              onPressed: () => pressed++,
            ),
          ],
        ),
      );

      expect(
        tester.getSize(find.byKey(const Key('primary-icon-button'))),
        const Size(44, 44),
      );
      expect(find.byTooltip('수정'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(find.byKey(const Key('primary-icon-button')));
      await tester.tap(find.byKey(const Key('loading-icon-button')));

      expect(pressed, 1);
    },
  );

  testWidgets('AppIconButton emits haptic feedback for destructive action', (
    tester,
  ) async {
    final hapticCalls = <String?>[];

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          hapticCalls.add(call.arguments as String?);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpComponent(
      AppIconButton(
        key: const Key('destructive-haptic-button'),
        icon: Icons.delete_outline,
        tooltip: '삭제',
        variant: AppIconButtonVariant.destructive,
        onPressed: () {},
      ),
    );

    await tester.tap(find.byKey(const Key('destructive-haptic-button')));

    expect(hapticCalls, contains('HapticFeedbackType.mediumImpact'));
  });
}

extension on WidgetTester {
  Future<void> pumpComponent(Widget child) {
    return pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(body: Center(child: child)),
      ),
    );
  }
}
