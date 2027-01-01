import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/currency_selection_bottom_sheet.dart';

void main() {
  testWidgets('통화를 찾아 고르면 키보드와 창이 닫히는 동안 오류가 없다', (tester) async {
    addTearDown(tester.view.reset);
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () async =>
                        chosen = await showCurrencySelectionBottomSheet(
                          context: context,
                          currencies: const ['JPY', 'KRW', 'USD'],
                          selectedCurrency: 'KRW',
                          title: '통화 선택',
                        ),
                child: const Text('열기'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.enterText(find.byType(TextField), 'jp');
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('JPY'));
    for (final inset in [400.0, 200.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();

    expect(chosen, 'JPY');
    expect(find.byType(TextField), findsNothing);
  });
}
