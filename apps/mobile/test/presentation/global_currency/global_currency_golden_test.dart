import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/global_currency/widgets/currency_amount_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_summary_card.dart';

import '../../support/golden_fonts.dart';

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('only the KWD estimate ceilings a 1.3 won payment', (
    tester,
  ) async {
    final fx = FxSnapshot.manualActual(rate: '1300');
    final posted = MoneyMinor.convert(
      originalMinor: BigInt.one,
      originalExponent: 3,
      baseExponent: 0,
      rate: DecimalRate.parse(fx.rate),
    );
    expect(posted, BigInt.one);
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: CurrencyAmountCard(
            title: 'Kuwait coffee',
            originalAmountMinor: BigInt.one,
            originalCurrency: 'KWD',
            originalExponent: 3,
            baseAmountMinor: posted,
            baseCurrency: 'KRW',
            baseExponent: 0,
            fx: fx,
            displayCurrency: 'KRW',
          ),
        ),
      ),
    );
    expect(find.text('KWD 0.001'), findsOneWidget);
    expect(find.text('1 KWD = 1,300 KRW'), findsOneWidget);
    expect(find.text('약 ₩2'), findsOneWidget);
    expect(find.text('KRW 1'), findsOneWidget);
    expect(find.text('KRW 2'), findsNothing);
  });

  for (final fixture in const [
    (name: 'light_390', size: Size(390, 844), dark: false),
    (name: 'dark_768', size: Size(768, 1024), dark: true),
  ]) {
    testWidgets('global currency ${fixture.name}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = fixture.size;
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: fixture.dark ? darkTheme : lightTheme,
          home: Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: AppSpacing.all24,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TripCurrencySummaryCard(
                      summary: TripCurrencySummary(
                        baseCurrency: 'JPY',
                        confirmedTotalMinor: BigInt.from(31000),
                        draftCount: BigInt.one,
                        isComplete: false,
                      ),
                      baseExponent: 0,
                      legacyOrMissingShareCount: 1,
                      displayCurrency: 'KRW',
                      ratesBaseCurrency: 'USD',
                      displayRates: const {'USD': 1, 'JPY': 150, 'KRW': 1300},
                      isOwner: true,
                      onChangeBaseCurrency: () {},
                    ),
                    Gaps.h16,
                    CurrencyAmountCard(
                      title: 'Kuwait coffee',
                      originalAmountMinor: BigInt.one,
                      originalCurrency: 'KWD',
                      originalExponent: 3,
                      baseAmountMinor: BigInt.from(1300),
                      baseCurrency: 'KRW',
                      baseExponent: 0,
                      // Synthetic unit rate: 0.001 KWD posts exactly 1300 KRW.
                      fx: FxSnapshot.manualActual(rate: '1300000'),
                      displayCurrency: 'KRW',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final card = tester.widget<CurrencyAmountCard>(
        find.byType(CurrencyAmountCard),
      );
      expect(
        card.baseAmountMinor,
        MoneyMinor.convert(
          originalMinor: card.originalAmountMinor,
          originalExponent: card.originalExponent,
          baseExponent: card.baseExponent,
          rate: DecimalRate.parse(card.fx.rate),
        ),
      );
      expect(find.text('JPY 31,000'), findsOneWidget);
      expect(find.text('약 ₩268,667'), findsOneWidget);
      expect(find.text('KWD 0.001'), findsOneWidget);
      expect(find.text('1 KWD = 1,300,000 KRW'), findsOneWidget);
      expect(find.text('약 ₩1,300'), findsOneWidget);
      expect(find.text('KRW 1,300'), findsOneWidget);
      expect(find.text('직접 입력 · 실제 결제액 · 확인 필요'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/global_currency_${fixture.name}.png'),
      );
    });
  }
}
