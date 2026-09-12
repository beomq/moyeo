import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_expense_plan.dart';

void main() {
  const catalog = [
    CurrencyCatalogEntry(code: 'KRW', exponent: 0, active: true),
    CurrencyCatalogEntry(code: 'USD', exponent: 2, active: true),
    CurrencyCatalogEntry(code: 'KWD', exponent: 3, active: true),
  ];

  test('same currency preserves KWD 0.001 and writes genuine rate 1', () {
    final plan = GlobalCurrencyExpensePlan.build(
      catalog: catalog,
      title: 'Coffee',
      amountText: '0.001',
      originalCurrency: 'KWD',
      baseCurrency: 'KWD',
      rateText: '',
      paidBy: 'member-b',
      participantIds: const ['member-b'],
    );

    expect(plan.isDraft, isFalse);
    expect(plan.originalAmountMinor, BigInt.one);
    expect(plan.baseAmountMinor, BigInt.one);
    expect(plan.fx?.kind, FxKind.sameCurrency);
    expect(plan.fx?.rate, '1');
  });

  test('foreign currency without a rate is an explicit draft', () {
    final plan = GlobalCurrencyExpensePlan.build(
      catalog: catalog,
      title: 'Dinner',
      amountText: '10.25',
      originalCurrency: 'USD',
      baseCurrency: 'KRW',
      rateText: '',
      paidBy: 'member-a',
      participantIds: const ['member-b', 'member-a'],
    );

    expect(plan.isDraft, isTrue);
    expect(plan.fx, isNull);
    expect(plan.baseAmountMinor, isNull);
    expect(plan.participantAmountsMinor, isEmpty);
  });

  test('manual FX rounds half up and splits by canonical member id', () {
    final plan = GlobalCurrencyExpensePlan.build(
      catalog: catalog,
      title: 'Dinner',
      amountText: '10.25',
      originalCurrency: 'USD',
      baseCurrency: 'KRW',
      rateText: '1300.5',
      paidBy: 'payer-independent',
      participantIds: const ['member-b', 'member-a'],
    );

    expect(plan.baseAmountMinor, BigInt.from(13330));
    expect(plan.fx?.kind, FxKind.manualActual);
    expect(plan.participantIds, const ['member-a', 'member-b']);
    expect(plan.participantAmountsMinor, [
      BigInt.from(6665),
      BigInt.from(6665),
    ]);
    expect(plan.paidBy, 'payer-independent');
  });

  test('rejects precision beyond the selected currency exponent', () {
    expect(
      () => GlobalCurrencyExpensePlan.build(
        catalog: catalog,
        title: 'Too precise',
        amountText: '0.0001',
        originalCurrency: 'KWD',
        baseCurrency: 'KRW',
        rateText: '1000',
        paidBy: 'member-a',
        participantIds: const ['member-a'],
      ),
      throwsFormatException,
    );
  });
}
