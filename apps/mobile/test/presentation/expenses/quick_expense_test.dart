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
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';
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

/// 경비를 적는 세 곳.
enum _Form { quick, long, schedule }

const _dollars = Result<ExpenseCurrencyDefaults, Exception>.success(
  ExpenseCurrencyDefaults(currencyByStopId: {}, orderedCurrencies: ['USD']),
);

void main() {
  void sheetTest(
    String name,
    Future<void> Function(WidgetTester tester, ExpenseFixture h, _Rates rates)
    body, {
    void Function(ExpenseFixture h, _Rates rates)? arrange,
    DateTime? now,
    _Form form = _Form.quick,
    Future<Result<ExpenseCurrencyDefaults, Exception>> Function()? defaults,
    bool tripLast = false,
  }) => testWidgets(name, (tester) async {
    final rates = _Rates();
    final currencies = defaults?.call();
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
      if (!tripLast) await h.open();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.box,
          child: ProviderScope(
            overrides: [
              if (currencies != null)
                expenseCurrencyDefaultsProvider.overrideWith(
                  (_, _) => currencies,
                ),
            ],
            child: MaterialApp.router(
              theme: lightTheme,
              supportedLocales: const [Locale('ko', 'KR')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              routerConfig: router,
            ),
          ),
        ),
      );
      final list = tester.element(find.text('목록'));
      unawaited(switch (form) {
        _Form.quick => showQuickExpenseSheet(list, tripId: journey),
        _Form.long => router.push('/trips/$journey/expense/add'),
        _Form.schedule => AddExpenseBottomSheet.show(
          context: list,
          schedule: schedule,
          workspace: h.access.workspace,
        ),
      });
      if (tripLast) {
        await tester.pump();
        await h.open();
      }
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
    expect(find.textContaining('두 번 적히지 않아요'), findsOneWidget);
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

  Future<void> reopen(WidgetTester tester) async {
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    unawaited(
      showQuickExpenseSheet(tester.element(find.text('목록')), tripId: journey),
    );
    await tester.pumpAndSettle();
  }

  sheetTest('답을 잃고 창을 닫아도 다시 열면 그 경비를 그대로 이어 보낸다', (tester, h, _) async {
    await fill(tester);
    await save(tester);
    await reopen(tester);
    expect(find.text('10.25'), findsOneWidget);
    expect(find.textContaining('두 번 적히지 않아요'), findsOneWidget);
    await save(tester);
    expect(h.writes, hasLength(2));
    expect(h.writes.last.$2, h.writes.first.$2);
    expect(h.inserted, hasLength(1));
    // 답을 받았으면 다음에 연 창은 비어 있다.
    unawaited(
      showQuickExpenseSheet(tester.element(find.text('목록')), tripId: journey),
    );
    await tester.pumpAndSettle();
    expect(find.text('10.25'), findsNothing);
    expect(find.textContaining('확인하지 못했어요'), findsNothing);
  }, arrange: (h, _) => h.lose = true);

  sheetTest('답을 잃은 뒤 직접 적은 제목만 바꿔도 새 경비라고 알린다', (tester, h, _) async {
    await tester.enterText(find.byKey(const Key('quick-amount')), '10.25');
    await tester.tap(find.text('직접 적기'));
    await tester.pumpAndSettle();
    final title = find.byType(TextField).last;
    await tester.enterText(title, '점심');
    await save(tester);
    expect(find.textContaining('두 번 적히지 않아요'), findsOneWidget);
    await tester.enterText(title, '점심 수정');
    await tester.pump();
    expect(find.textContaining('두 번 적히지 않아요'), findsNothing);
    expect(find.textContaining('바꿔서 적으면 새 경비가 되니'), findsOneWidget);
    await tester.enterText(title, '점심');
    await tester.pump();
    expect(find.textContaining('두 번 적히지 않아요'), findsOneWidget);
    await save(tester);
    expect(h.inserted, hasLength(1));
  }, arrange: (h, _) => h.lose = true);

  sheetTest('답을 잃은 경비를 바꾸거나 새로 적으면 새 경비라고 알린다', (tester, h, _) async {
    await fill(tester);
    await save(tester);
    await reopen(tester);
    await tester.enterText(find.byKey(const Key('quick-amount')), '20');
    await tester.pumpAndSettle();
    expect(find.textContaining('바꿔서 적으면 새 경비가 되니'), findsOneWidget);
    await tester.tap(find.text('이건 두고 새 경비 적기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('확인하지 못했어요'), findsNothing);
    expect(find.text('20'), findsNothing);
    await fill(tester);
    await save(tester);
    expect(h.inserted, hasLength(2));
  }, arrange: (h, _) => h.lose = true);

  for (final form in _Form.values) {
    Future<void> write(WidgetTester tester, String amount) async {
      if (form == _Form.quick) {
        await tester.enterText(find.byKey(const Key('quick-amount')), amount);
        await tester.tap(find.text('편의점'));
      } else {
        final fields = find.byType(TextField);
        await tester.enterText(fields.first, '편의점');
        await tester.enterText(fields.at(form == _Form.long ? 2 : 1), amount);
      }
      await tester.pumpAndSettle();
    }

    Future<void> finish(WidgetTester tester) async {
      final button = find.text(switch (form) {
        _Form.quick => '기록하기',
        _Form.long => '등록 완료',
        _Form.schedule => '경비 등록',
      });
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    late Completer<Result<ExpenseCurrencyDefaults, Exception>> after;
    sheetTest(
      '금액을 적은 뒤에 온 통화는 적은 1,000원을 바꾸지 않는다 · ${form.name}',
      form: form,
      defaults: () => (after = Completer()).future,
      (tester, h, _) async {
        await write(tester, '1000');
        after.complete(_dollars);
        await tester.pumpAndSettle();
        if (form == _Form.quick) expect(find.text('USD'), findsOneWidget);
        await finish(tester);
        final sent = h.writes.single.$2;
        expect(sent['p_original_currency'], 'KRW');
        expect(sent['p_base_amount_minor'], '1000');
      },
    );

    late Completer<Result<ExpenseCurrencyDefaults, Exception>> early;
    sheetTest(
      '금액을 적기 전에 온 통화는 골라 둔다 · ${form.name}',
      form: form,
      defaults: () => (early = Completer()).future,
      (tester, h, _) async {
        early.complete(_dollars);
        await tester.pumpAndSettle();
        await write(tester, '10');
        await finish(tester);
        expect(h.writes.single.$2['p_original_currency'], 'USD');
        expect(h.writes.single.$2['p_original_amount_minor'], '1000');
      },
    );
  }

  late Completer<Result<ExpenseCurrencyDefaults, Exception>> touched;
  sheetTest('통화를 손으로 고른 뒤에 온 통화는 칩만 늘린다', (tester, h, _) async {
    await tester.tap(find.text('원'));
    await tester.pump();
    touched.complete(_dollars);
    await tester.pumpAndSettle();
    expect(find.text('USD'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('quick-amount')), '1000');
    await tester.tap(find.text('편의점'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(h.writes.single.$2['p_original_currency'], 'KRW');
  }, defaults: () => (touched = Completer()).future);

  sheetTest(
    '통화가 여행보다 먼저 와도 골라 둔다',
    (tester, h, _) async {
      await fill(tester);
      await save(tester);
      expect(h.writes.single.$2['p_original_currency'], 'USD');
    },
    defaults: () async => _dollars,
    tripLast: true,
  );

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
