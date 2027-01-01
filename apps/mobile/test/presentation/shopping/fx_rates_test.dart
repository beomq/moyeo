import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/shopping_purchase_repository.dart';
import 'package:moyeo/presentation/global_currency/widgets/currency_amount_card.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';

import 'purchase_fixture.dart' show capture, frame, loadFonts;

void main() {
  setUpAll(loadFonts);
  final fields = find.byType(TextField);

  for (final (name, snapshot, estimate) in [
    ('usd', FxSnapshot.manualActual(rate: '1300.5'), '약 ₩13,331'),
    (
      'precise',
      FxSnapshot.reference(
        rate: '1300.0000000000000001',
        provider: '기준 환율',
        quotedAt: DateTime.utc(2025),
        rateDate: '2025-01-01',
        fetchedAt: DateTime.utc(2025),
      ),
      '약 ₩13,326',
    ),
    (
      'unknown',
      FxSnapshot.fromJson({'fx_kind': 'legacy_unknown', 'fx_to_base': '1'}),
      null,
    ),
  ]) {
    testWidgets('KRW reference separate from stored ledger: $name', (
      tester,
    ) async {
      final stored = name == 'precise' ? 13325 : 13330;
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: lightTheme,
            home: Scaffold(
              body: CurrencyAmountCard(
                title: '기념품',
                originalAmountMinor: BigInt.from(1025),
                originalCurrency: 'USD',
                originalExponent: 2,
                baseAmountMinor: BigInt.from(stored),
                baseCurrency: 'KRW',
                baseExponent: 0,
                displayCurrency: 'KRW',
                fx: snapshot,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'reference-$name');
      expect(find.text('USD 10.25'), findsOneWidget);
      if (estimate == null) {
        expect(find.textContaining('약 ₩'), findsNothing);
        expect(find.textContaining('USD 1 ='), findsNothing);
        expect(find.textContaining('1 USD'), findsNothing);
        expect(find.textContaining('≈'), findsNothing);
        expect(find.text('환율 정보 없음'), findsOneWidget);
      } else {
        expect(find.text('1 USD ≈ 1,301 KRW'), findsOneWidget);
        expect(find.textContaining(' = '), findsNothing);
        expect(find.text(estimate), findsOneWidget);
      }
      expect(
        find.text(name == 'precise' ? 'KRW 13,325' : 'KRW 13,330'),
        findsOneWidget,
      );
    });
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.ensureVisible(find.text('확인'));
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
  }

  for (final (source, price, exponent, quote, perUnit, minor, stored, estimate)
      in [
        ('JPY', '350', 0, '930.01', '9.3001', '350', '3255', '3,256'),
        ('USD', '10.25', 2, '1300.5', '1300.5', '1025', '13330', '13,331'),
        ('JPY', '100', 0, '930', '9.3', '100', '930', '930'),
      ]) {
    testWidgets('$source $price at $quote retains exact purchase input', (
      tester,
    ) async {
      final submitted = <PurchaseInput>[];
      await _open(tester, source, exponent, submitted);
      expect(tester.widget<TextField>(fields.last).controller!.text, isEmpty);
      await tester.enterText(fields.first, price);
      await tester.enterText(fields.last, quote);
      await tester.pumpAndSettle();
      expect(find.text('약 ₩$estimate'), findsOneWidget);
      if (source == 'USD') {
        expect(find.text('실제 환율 (1 USD → KRW)'), findsOneWidget);
        await capture(tester, 'usd');
      }
      await confirm(tester);
      expect(submitted.single, (minor: minor, register: true, rate: perUnit));
      expect(
        MoneyMinor.convert(
          originalMinor: BigInt.parse(submitted.single.minor!),
          originalExponent: exponent,
          baseExponent: 0,
          rate: DecimalRate.parse(submitted.single.rate!),
        ),
        BigInt.parse(stored),
      );
    });
  }

  testWidgets('invalid quote, toggle and reopen preserve units', (
    tester,
  ) async {
    final submitted = <PurchaseInput>[];
    await _open(tester, 'JPY', 0, submitted);
    await tester.enterText(fields.first, '350');
    for (final invalid in ['0', '1e2', '930.00000000001']) {
      await tester.enterText(fields.last, invalid);
      await confirm(tester);
      expect(submitted, isEmpty);
      expect(find.text(invalid), findsOneWidget);
      expect(find.textContaining('약 ₩'), findsNothing);
    }
    expect(find.textContaining('소수 10자리'), findsOneWidget);
    await capture(tester, 'precision');
    await tester.enterText(fields.last, '930.01');
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('930.01'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('구매하기'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(fields.last).controller!.text, isEmpty);
    await tester.enterText(fields.first, '350');
    await tester.enterText(fields.last, '930.0000000001');
    await confirm(tester);
    expect(submitted.single.rate, '9.300000000001');
  });

  for (final width in [320.0, 768.0]) {
    for (final dark in [false, true]) {
      final name = '${width.toInt()}-${dark ? 'dark' : 'light'}';
      testWidgets('JPY quote and original ledger $name', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, width == 320 ? 640 : 900);
        addTearDown(tester.view.reset);
        await _open(tester, 'JPY', 0, [], dark: dark);
        await tester.enterText(fields.first, '350');
        await tester.enterText(fields.last, '930.01');
        await tester.pumpAndSettle();
        await capture(tester, 'jpy-$name');
        final price = tester.widget<TextField>(fields.first).decoration!;
        final rate = tester.widget<TextField>(fields.last).decoration!;
        expect(rate.filled, isTrue);
        expect(rate.fillColor, price.fillColor);
        expect(rate.border, price.border);
        expect(rate.contentPadding, price.contentPadding);
        final input = tester.widget<EditableText>(
          find.byType(EditableText).last,
        );
        expect(input.focusNode.hasFocus, isTrue);
        await tester.tap(find.text('취소'));
        await tester.pumpAndSettle();
        await capture(tester, 'card-$name');
        expect(find.text('JPY 350'), findsOneWidget);
          expect(find.text('KRW 3,255'), findsOneWidget);
        expect(find.text('100 JPY ≈ 931 KRW'), findsOneWidget);
        expect(find.textContaining(' = '), findsNothing);
        expect(rate.labelText, contains('100 JPY → KRW'));
        expect(tester.takeException(), isNull);
      });
    }
  }
}

Future<void> _open(
  WidgetTester tester,
  String source,
  int exponent,
  List<PurchaseInput> submitted, {
  bool dark = false,
}) async {
  void purchase(BuildContext context) {
    showDialog<PurchaseOutcome>(
      context: context,
      builder:
          (_) => ShoppingPurchaseDialog(
            item: ShoppingItem(
              id: 'item',
              tripId: 'trip',
              createdBy: 'owner',
              createdAt: '2026-12-22',
              updatedAt: '2026-12-22',
              name: '초콜릿',
              currency: source,
            ),
            exponent: exponent,
            base: 'KRW',
            submit: (input, key) async {
              submitted.add(input);
              return PurchaseOutcome.created;
            },
          ),
    );
  }

  await tester.pumpWidget(
    RepaintBoundary(
      key: frame,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? darkTheme : lightTheme,
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              CurrencyAmountCard(
                title: '기념품',
                originalAmountMinor: BigInt.from(350),
                originalCurrency: 'JPY',
                originalExponent: 0,
                baseAmountMinor: BigInt.from(3255),
                baseCurrency: 'KRW',
                baseExponent: 0,
                fx: FxSnapshot.manualActual(rate: '9.3001'),
              ),
              Builder(
                builder:
                    (context) => TextButton(
                      onPressed: () => purchase(context),
                      child: const Text('구매하기'),
                    ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('구매하기'));
  await tester.pumpAndSettle();
}
