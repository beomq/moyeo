import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/viewmodels/reference_rate.dart';
import 'package:moyeo/presentation/expenses/widgets/quick_expense_sheet.dart';
import 'package:moyeo/presentation/global_currency/global_currency_format.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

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
    DateTime? now,
  }) => testWidgets(name, (tester) async {
    final rates = _Rates();
    await http.runWithClient(() async {
      final h =
          (await tester.runAsync(
            () async => ExpenseFixture(now: now ?? DateTime(2026, 12, 20, 12)),
          ))!;
      arrange?.call(h, rates);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('목록')),
          ),
          GoRoute(
            path: '/trips/:tripId/expense/add',
            builder:
                (_, state) => AddExpenseScreen(
                  tripId: state.pathParameters['tripId']!,
                  draft: state.extra as ExpenseDraft?,
                ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await h.open();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.box,
          child: MaterialApp.router(
            theme: lightTheme,
            supportedLocales: const [Locale('ko', 'KR')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: router,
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

  sheetTest('저장하는 동안에는 닫히지 않아 거절된 것을 알린다', (tester, h, _) async {
    await fill(tester);
    h.hold = Completer<void>();
    await tester.tap(find.text('기록하기'));
    await tester.pump();
    final amount = find.byKey(const Key('quick-amount'));
    await tester.tapAt(const Offset(20, 20));
    await tester.pump(const Duration(seconds: 1));
    expect(amount, findsOneWidget);
    for (final from in [
      tester.getTopLeft(find.byType(BottomSheet)) + const Offset(200, 10),
      tester.getCenter(amount),
    ]) {
      await tester.flingFrom(from, const Offset(0, 400), 2000);
      await tester.pump(const Duration(seconds: 1));
      expect(amount, findsOneWidget);
    }
    h.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('내역이 변경됐어요'), findsOneWidget);
    // 답이 온 뒤에는 전처럼 닫힌다.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(amount, findsNothing);
  }, arrange: (h, _) => h.stale = true);

  for (final way in ['바깥', '끌기', '닫기']) {
    sheetTest('저장의 답이 온 뒤에는 목록을 읽지 못해도 닫을 수 있다 · $way', (tester, h, _) async {
      await fill(tester);
      h.page = Completer<void>();
      await save(tester);
      expect(h.writes, hasLength(1));
      expect(find.text('경비를 저장했어요.'), findsOneWidget);
      expect(find.text('기록하기'), findsNothing);
      switch (way) {
        case '바깥':
          await tester.tapAt(const Offset(20, 20));
        case '끌기':
          await tester.flingFrom(
            tester.getCenter(find.text('경비를 저장했어요.')),
            const Offset(0, 400),
            2000,
          );
        case _:
          await tester.tap(find.text('닫기'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      h.page!.complete();
      await tester.pumpAndSettle();
      expect(h.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  sheetTest('오늘이 아닌 날로 적히면 그날을 보여 주고 바꿀 수 있다', (tester, h, _) async {
    await fill(tester);
    await tester.tap(find.text('12월 20일 일요일로 적어요 · 바꾸기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('21'));
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('12월 21일 월요일로 적어요 · 바꾸기'), findsOneWidget);
    await save(tester);
    expect(h.writes.single.$2['p_expense_date'], '2026-12-21');
  }, now: DateTime(2026, 12, 5));

  sheetTest('오늘로 적을 때는 날짜를 묻지 않는다', (tester, h, _) async {
    await fill(tester);
    expect(find.textContaining('로 적어요'), findsNothing);
    await save(tester);
    expect(h.writes.single.$2['p_expense_date'], '2026-12-20');
  });

  for (final edited in [false, true]) {
    sheetTest('긴 화면으로 가도 적던 것이 남는다 · 환율 ${edited ? '고침' : '그대로'}', (
      tester,
      h,
      _,
    ) async {
      await fill(tester);
      await tester.tap(find.bySemanticsLabel('나눌 사람 동행인'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('날짜, 메모, 개인 지출까지 적기'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('편의점'), findsOneWidget);
      expect(find.text('10.25'), findsOneWidget);
      final rate = find.widgetWithText(TextField, '1300');
      if (edited) await tester.enterText(rate, '1310');
      await tester.ensureVisible(find.text('등록 완료'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('등록 완료'));
      await tester.pumpAndSettle();
      final sent = h.writes.single.$2;
      expect(sent['p_title'], '편의점');
      expect(sent['p_original_currency'], 'USD');
      expect(sent['p_participant_ids'], unorderedEquals([writer, payer]));
      expect(sent['p_fx_kind'], edited ? 'manual_actual' : 'reference');
      expect(sent['p_provider'], edited ? isNull : 'ExchangeRate-API');
    });
  }

  sheetTest('나눌 사람이 떠나면 남은 사람끼리 한 번에 나눈다', (tester, h, _) async {
    await fill(tester);
    h
      ..payerDeparted = true
      ..revision += 1;
    await h.box
        .read(currentUserTripWorkspaceProvider(journey).notifier)
        .refreshSections({...expenseSection, WorkspaceSection.members});
    await tester.pumpAndSettle();
    expect(find.text('나눌 사람이 여행을 떠났어요.'), findsOneWidget);
    await save(tester);
    expect(h.writes, isEmpty);
    await tester.tap(find.text('남은 2명이 나누기'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(
      h.writes.single.$2['p_participant_ids'],
      unorderedEquals([writer, debtor]),
    );
  });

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
