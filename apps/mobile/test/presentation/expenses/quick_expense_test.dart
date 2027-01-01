import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/reference_rate.dart';
import 'package:moyeo/presentation/expenses/widgets/quick_expense_sheet.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';

import 'expense_mutation_fixture.dart';

final _quoted = DateTime.utc(2026, 12, 20, 0, 2, 31);

/// 환율을 주는 곳. `wonPerDollar`가 없으면 연결이 끊긴 것이다.
class _Rates {
  double? wonPerDollar = 1300;
  Completer<void>? hold;

  Future<http.Response> reply(http.Request request) async {
    if (request.url.host != 'open.er-api.com') {
      throw StateError('${request.url}');
    }
    await hold?.future;
    final rate = wonPerDollar;
    if (rate == null) throw http.ClientException('연결 끊김');
    return http.Response(
      jsonEncode({
        'result': 'success',
        'base_code': 'KRW',
        'time_last_update_unix': _quoted.millisecondsSinceEpoch ~/ 1000,
        'rates': {'KRW': 1, 'USD': 1 / rate},
      }),
      200,
    );
  }
}

void main() {
  void sheetTest(
    String name,
    Future<void> Function(WidgetTester tester, ExpenseFixture h, _Rates rates)
    body, {
    void Function(ExpenseFixture h, _Rates rates)? arrange,
  }) => testWidgets(name, (tester) async {
    final rates = _Rates();
    await http.runWithClient(() async {
      final h =
          (await tester.runAsync(
            () async => ExpenseFixture(now: DateTime(2026, 12, 20, 12)),
          ))!;
      arrange?.call(h, rates);
      await h.open();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.box,
          child: MaterialApp(
            theme: lightTheme,
            home: const Scaffold(body: Text('목록')),
          ),
        ),
      );
      unawaited(
        showQuickExpenseSheet(tester.element(find.text('목록')), tripId: journey),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await body(tester, h, rates);
    }, () => MockClient(rates.reply));
  });

  Future<void> fill(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('quick-amount')), '10.25');
    await tester.tap(find.text('편의점'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('기록하기'));
    await tester.pumpAndSettle();
  }

  sheetTest('받아 온 환율은 직접 넣은 값이 아니라 기준 환율로, 출처와 때를 갖춰 저장한다', (
    tester,
    h,
    _,
  ) async {
    await fill(tester);
    expect(find.text('약 13,325원 · 12월 20일 환율 1 USD = 1300원'), findsOneWidget);
    await save(tester);
    final (op, sent) = h.writes.single;
    expect(op, 'create_expense_v2');
    expect(sent, containsPair('p_title', '편의점'));
    expect(sent, containsPair('p_original_amount_minor', '1025'));
    expect(sent, containsPair('p_base_amount_minor', '13325'));
    expect(sent, containsPair('p_fx_kind', 'reference'));
    expect(sent, containsPair('p_fx_to_base', '1300'));
    expect(sent, containsPair('p_provider', 'ExchangeRate-API'));
    expect(sent, containsPair('p_quoted_at', _quoted.toIso8601String()));
    expect(sent, containsPair('p_rate_date', '2026-12-20'));
    expect(DateTime.parse(sent['p_fetched_at'] as String).isUtc, isTrue);
    expect(find.byKey(const Key('quick-amount')), findsNothing);
  });

  sheetTest('답을 잃고 다시 누르면 환율이 그새 바뀌어도 같은 경비로 보낸다', (tester, h, rates) async {
    await fill(tester);
    await save(tester);
    expect(find.textContaining('저장 결과를 확인하지 못했어요'), findsOneWidget);
    rates.wonPerDollar = 1400;
    final dashboard = tripDashboardViewModelProvider(journey);
    expect(h.box.refresh(dashboard).rates, isNull);
    h.box.read(dashboard.notifier).ensureRates();
    await tester.pumpAndSettle();
    expect(h.box.read(dashboard).rates!['USD'], 1 / 1400);
    await save(tester);
    expect(h.writes, hasLength(2));
    expect(h.writes.last.$2, h.writes.first.$2);
    expect(h.inserted, hasLength(1));
  }, arrange: (h, _) => h.lose = true);

  sheetTest('연달아 눌러도 한 번만 저장한다', (tester, h, _) async {
    await fill(tester);
    h.hold = Completer<void>();
    final button = find.text('기록하기');
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    await tester.tapAt(
      tester.getCenter(find.byType(CircularProgressIndicator)),
    );
    h.hold!.complete();
    await tester.pumpAndSettle();
    expect(h.writes, hasLength(1));
  });

  sheetTest(
    '환율을 받지 못하면 그렇다고 알리고 환율 없이 적어 둔다',
    (tester, h, _) async {
      await fill(tester);
      expect(find.textContaining('환율을 받지 못했어요.'), findsOneWidget);
      await save(tester);
      expect(h.writes.single.$1, 'save_expense_currency_draft');
      expect(h.writes.single.$2, isNot(contains('p_fx_to_base')));
    },
    arrange: (_, rates) => rates.wonPerDollar = null,
  );

  sheetTest(
    '환율을 받는 동안에는 받지 못했다고 하지 않는다',
    (tester, h, rates) async {
      await tester.tap(find.text('USD'));
      await tester.pump();
      expect(find.textContaining('환율을 받는 중이에요.'), findsOneWidget);
      rates.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('12월 20일 환율'), findsOneWidget);
    },
    arrange: (_, rates) => rates.hold = Completer<void>(),
  );

  sheetTest('저장하지 못하면 적은 것을 남기고 이유를 알린다', (tester, h, _) async {
    await fill(tester);
    await save(tester);
    expect(find.textContaining('내역이 변경됐어요'), findsOneWidget);
    expect(find.text('10.25'), findsOneWidget);
    expect(find.text('기록하기').hitTestable(), findsOneWidget);
  }, arrange: (h, _) => h.stale = true);

  sheetTest('저장한 뒤 다시 읽지 못하면 또 적지 않고 새로고침을 보여 준다', (tester, h, _) async {
    await fill(tester);
    h.offline = true;
    await save(tester);
    expect(h.writes, hasLength(1));
    expect(find.text('저장 완료 · 새로고침'), findsOneWidget);
    expect(find.text('기록하기'), findsNothing);
    h.offline = false;
    await tester.tap(find.text('저장 완료 · 새로고침'));
    await tester.pumpAndSettle();
    expect(find.text('저장 완료 · 새로고침'), findsNothing);
    expect(h.writes, hasLength(1));
  });

  sheetTest('화면 읽기는 낸 사람과 나눌 사람을 구별해 읽는다', (tester, h, _) async {
    final semantics = tester.ensureSemantics();
    SemanticsNode node(String label) =>
        tester.getSemantics(find.bySemanticsLabel(label));
    expect(node('낸 사람 결제자'), isNot(isSemantics(isSelected: true)));
    expect(node('나눌 사람 결제자'), isSemantics(isSelected: true, isButton: true));
    await tester.tap(find.bySemanticsLabel('낸 사람 결제자'));
    await tester.pumpAndSettle();
    expect(node('낸 사람 결제자'), isSemantics(isSelected: true, isButton: true));
    expect(find.bySemanticsLabel(RegExp('금액')), findsOneWidget);
    semantics.dispose();
  });

  group('기준 환율', () {
    FxSnapshot? rate(String from, String to, Map<String, double> perWon) =>
        referenceRate(
          currency: from,
          base: to,
          ratesBase: 'KRW',
          rates: perWon,
          quotedAt: _quoted,
          fetchedAt: _quoted,
        );

    test('작은 환율도 다섯 자리까지 지킨다', () {
      expect(rate('JPY', 'KRW', {'JPY': 0.10626})!.rate, '9.4109');
      expect(rate('KRW', 'USD', {'USD': 0.00071623})!.rate, '0.00071623');
      expect(
        rate('GBP', 'USD', {'GBP': 0.0005, 'USD': 0.0006367})!.rate,
        '1.2734',
      );
    });

    test('모르는 통화나 매긴 때를 모르는 환율은 쓰지 않는다', () {
      expect(rate('EUR', 'KRW', {'JPY': 0.1}), isNull);
      expect(
        referenceRate(
          currency: 'JPY',
          base: 'KRW',
          ratesBase: 'KRW',
          rates: {'JPY': 0.1},
          quotedAt: null,
          fetchedAt: _quoted,
        ),
        isNull,
      );
    });

    test('적을 때 새 환율이었으면 날이 지나도 오래됐다고 하지 않는다', () {
      String label(Duration age) => fxProvenanceLabel(
        FxSnapshot.reference(
          rate: '9.4109',
          provider: 'ExchangeRate-API',
          quotedAt: _quoted,
          rateDate: '2026-12-20',
          fetchedAt: _quoted.add(age),
        ),
      );
      expect(label(const Duration(hours: 20)), contains('· 기준 환율'));
      expect(label(const Duration(hours: 72)), contains('오래된 환율'));
    });
  });
}
