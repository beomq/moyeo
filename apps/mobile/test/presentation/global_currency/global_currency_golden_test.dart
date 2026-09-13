import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/global_currency/widgets/currency_amount_card.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_summary_card.dart';

void main() {
  setUpAll(() async {
    final loader =
        FontLoader('SUIT')
          ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/SUIT-Medium.ttf'))
          ..addFont(rootBundle.load('assets/fonts/SUIT-SemiBold.ttf'))
          ..addFont(rootBundle.load('assets/fonts/SUIT-Bold.ttf'));
    await loader.load();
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
                      fx: FxSnapshot.manualActual(rate: '1300'),
                      displayCurrency: 'KRW',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/global_currency_${fixture.name}.png'),
      );
    });
  }
}
