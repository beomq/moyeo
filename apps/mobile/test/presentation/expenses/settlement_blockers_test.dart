import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/screens/settle_screen.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';

import '../../core/util/settlement_wire_test.dart' show Json, id;
import 'expense_mutation_fixture.dart';
import 'settlement_batch_fixture.dart';

/// 서버가 정산을 거절하는 경비의 종류.
enum _Kind {
  healthy,

  /// 환율 기록이 생기기 전의 경비.
  record,

  /// 그 가운데 공금으로 쓴 것.
  common,

  /// 그 가운데 셋이 나눠 1원보다 작은 돈이 남은 것.
  thirds,

  /// 그 가운데 이미 끝났다고 표시한 것.
  recordClosed,

  /// 받은 표시 없이 끝났다고만 표시한 것.
  closed,
  sum,
  departed,
  erased,
  draft,
}

const _reasons = {
  _Kind.record: ['legacy'],
  _Kind.common: ['legacy'],
  _Kind.thirds: ['legacy'],
  _Kind.recordClosed: ['ambiguous_status', 'legacy'],
  _Kind.closed: ['ambiguous_status'],
  _Kind.sum: ['sum_mismatch'],
  _Kind.departed: ['departed'],
  _Kind.erased: ['account_erased'],
  _Kind.draft: ['draft'],
};

class _Old extends BatchFixture {
  _Old(this.kind, {super.user, this.gone, this.role = 'owner', super.stage}) {
    hasDraft = kind == _Kind.draft;
    writerRole = role;
  }

  _Kind kind;
  final String? gone;
  final String role;

  /// 계정을 지운 사람. 서버는 그 몫을 없애거나 적은 사람을 결제자로 바꾸고, 답에는
  /// 합이 맞지 않는다고만 적는다. 지우는 것은 거절한다.
  String? erased;

  bool get _noLedger => const {
    _Kind.record,
    _Kind.common,
    _Kind.thirds,
    _Kind.recordClosed,
  }.contains(kind);

  @override
  Json get row {
    final data = super.row;
    final reasons = _reasons[kind] ?? const [];
    if (kind == _Kind.healthy || kind == _Kind.draft) return data;
    data.addAll({
      'reasons': reasons,
      'settlement_kind': kind == _Kind.common ? 'not_required' : 'review',
      'can_confirm_direct_receipt': false,
      'batch_id': null,
      if (reasons.contains('ambiguous_status')) 'settlement_status': 'settled',
      if (kind == _Kind.common) 'memo': '{"paymentType":"common"}',
    });
    if (_noLedger) {
      data.addAll({'ledger': null, 'shares': <Json>[]});
    }
    if (erased == payer) data['paid_by'] = writer;
    if (erased == debtor) {
      data
        ..['expense_participants'] = <Json>[]
        ..['shares'] = <Json>[];
    }
    if (kind == _Kind.thirds) {
      final first = data['expense_participants'][0] as Json;
      data['expense_participants'] = [
        for (final (n, user) in [debtor, payer, writer].indexed)
          {...first, 'id': id(90 + n), 'user_id': user, 'amount': 341.6667},
      ];
    }
    return data;
  }

  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    if (op == 'save_expense_change' && erased != null) {
      writes.add((op, jsonDecode(req.body) as Json));
      return http.Response(
        jsonEncode({'code': 'P0001', 'message': 'expense_locked'}),
        400,
        request: req,
        headers: _jsonType,
      );
    }
    if (op == 'expense_currency_drafts' && viewer != writer) {
      // 서버는 적은 사람에게만 보여 준다.
      return http.Response('[]', 200, request: req, headers: _jsonType);
    }
    final response = await super.reply(req);
    if (op == 'review_expense' && response.statusCode == 200) {
      kind = kind == _Kind.recordClosed ? _Kind.closed : _Kind.healthy;
    }
    final people = op == 'trip_members' || op == 'list_trip_member_displays';
    if (op != 'trip_settlement_snapshot' && !people) return response;
    var body = jsonDecode(utf8.decode(response.bodyBytes));
    if (people) {
      body = [
        for (final p in body as List)
          if ((p['user_id'] ?? p['id']) != gone) p,
      ];
    } else if (kind != _Kind.healthy) {
      (body as Json).addAll({'complete': false, 'reasons': _reasons[kind]});
      if (kind != _Kind.draft) {
        body.addAll({
          'ledger_count': _noLedger ? 0 : 1,
          'confirmed_total_minor': _noLedger ? '0' : '1025',
          if (stage == 'pending')
            'pending': {
              ...body['pending'] as Json,
              'expense_count': 0,
              'expense_ids': <String>[],
              'share_count': 0,
              'outstanding_minor': '0',
              'balances': <Json>[],
            },
        });
      }
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      request: req,
      headers: _jsonType,
    );
  }
}

const _jsonType = {'content-type': 'application/json; charset=utf-8'};

void main() {
  Future<_Old> open(
    WidgetTester tester,
    _Old Function() make, {
    bool fromTab = false,
  }) async {
    final h =
        (await tester.runAsync(() async {
          final fixture = make();
          await fixture.open();
          // 화면 없이 예약된 새로고침을 여기서 마친다. 남겨 두면 시험의 시계에서는
          // 끝나지 않아, 화면이 뜬 뒤의 새로고침이 모두 그 뒤에 묶인다.
          await Future<void>.delayed(Duration.zero);
          return fixture;
        }))!;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (_, _) =>
                  fromTab
                      ? Scaffold(
                        body: TripExpensesTab(
                          workspace: h.access.workspace,
                          read: h.access.read,
                        ),
                      )
                      : SettleScreen(tripId: journey),
        ),
        GoRoute(
          path: '/trips/:trip/expense/:id',
          builder:
              (_, state) => ExpenseDetailScreen(
                tripId: journey,
                expenseId: state.pathParameters['id']!,
                confirm: state.uri.queryParameters['confirm'] == '1',
              ),
          routes: [
            GoRoute(
              path: 'edit',
              builder:
                  (_, state) => AddExpenseScreen(
                    tripId: journey,
                    expenseId: state.pathParameters['id']!,
                    confirm: state.uri.queryParameters['confirm'] == '1',
                  ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.box,
        child: MaterialApp.router(theme: lightTheme, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return h;
  }

  Future<void> press(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  // writer는 적은 사람이고 여행장, payer는 결제자이고 게스트, debtor는 나눈 사람이다.
  final cases = <(String, _Old Function(), String, String?)>[
    ('이전 기록 · 적은 사람', () => _Old(_Kind.record), '금액을 한 번 확인해야 해요', '확인하기'),
    (
      '이전 기록 · 다른 사람',
      () => _Old(_Kind.record, user: payer),
      '적은 사람인 작성자님이 금액을 확인해야 해요',
      null,
    ),
    (
      '이전 기록 · 적은 사람이 게스트',
      () => _Old(_Kind.record, role: 'viewer'),
      '여행장이 메이트로 바꾸면 확인할 수 있어요',
      null,
    ),
    (
      '이전 기록 · 적은 사람이 떠남',
      () => _Old(_Kind.record, user: payer, gone: writer),
      '확인할 수 있는 사람은 적은 사람뿐인데 여행을 떠났어요',
      null,
    ),
    (
      '이전 기록 · 나눈 사람이 떠남',
      () => _Old(_Kind.record, gone: debtor),
      '결제자나 나눈 사람이 여행을 떠나 금액을 확인할 수 없어요',
      null,
    ),
    (
      '공금으로 쓴 이전 기록 · 적은 사람',
      () => _Old(_Kind.common),
      '금액을 한 번 확인해야 해요',
      '확인하기',
    ),
    (
      '딱 떨어지지 않는 이전 기록 · 적은 사람',
      () => _Old(_Kind.thirds),
      '지우고 새로 적어야 해요. 계정을 지운 멤버가 있던 경비면 지울 수 없고',
      '경비 열기',
    ),
    (
      '딱 떨어지지 않는 이전 기록 · 다른 사람',
      () => _Old(_Kind.thirds, user: payer),
      '작성자님이 지우고 새로 적어야 해요. 계정을 지운 멤버가',
      null,
    ),
    (
      '끝났다고 표시한 이전 기록 · 결제자는 아직 못 함',
      () => _Old(_Kind.recordClosed, user: payer),
      '적은 사람인 작성자님이 금액을 확인해야 해요',
      null,
    ),
    (
      '예전 마감 · 결제자',
      () => _Old(_Kind.closed, user: payer),
      '돈을 받았는지 확인해야 해요',
      '확인하기',
    ),
    (
      '예전 마감 · 다른 사람',
      () => _Old(_Kind.closed),
      '결제자인 결제자님이 돈을 받았는지 확인해야 해요',
      null,
    ),
    (
      '예전 마감 · 결제자가 떠남',
      () => _Old(_Kind.closed, gone: payer),
      '확인할 수 있는 사람은 결제자뿐인데 여행을 떠났어요',
      null,
    ),
    (
      '나눈 돈의 합이 다른 경비 · 적은 사람',
      () => _Old(_Kind.sum),
      '지우고 새로 적어야 해요. 계정을 지운 멤버가 있던 경비면 지울 수 없고',
      '경비 열기',
    ),
    (
      '나눈 돈의 합이 다른 경비 · 다른 사람',
      () => _Old(_Kind.sum, user: payer),
      '적은 사람인 작성자님이 지우고 새로 적어야 해요. 계정을 지운 멤버가',
      null,
    ),
    (
      '나눈 돈의 합이 다른 경비 · 적은 사람이 게스트',
      () => _Old(_Kind.sum, role: 'viewer'),
      '여행장이 메이트로 바꿔 주면 지우고 새로 적을 수 있어요. 계정을 지운 멤버가',
      null,
    ),
    (
      '나눈 돈의 합이 다른 경비 · 적은 사람이 떠남',
      () => _Old(_Kind.sum, user: payer, gone: writer),
      '지울 수 있는 적은 사람이 여행을 떠났어요',
      null,
    ),
    (
      '나눈 돈의 합이 다른 경비 · 나눈 사람이 떠남',
      () => _Old(_Kind.sum, gone: debtor),
      '결제자나 나눈 사람이 여행을 떠나 지울 수 없어요',
      null,
    ),
    (
      '갚지 않은 사람이 떠남',
      () => _Old(_Kind.departed, gone: debtor),
      '갚지 않은 돈이 남은 채',
      null,
    ),
    ('계정을 지운 사람이 있음', () => _Old(_Kind.erased), '계정을 지운 멤버가 있어', null),
    ('환율 없는 경비 · 적은 사람', () => _Old(_Kind.draft), '환율을 정해야 정산에', '환율 정하기'),
    (
      '환율 없는 경비 · 다른 사람',
      () => _Old(_Kind.draft, user: payer),
      '적은 사람에게만 보이는 경비예요',
      null,
    ),
    (
      '환율 없는 경비 · 나눌 사람이 떠남',
      () => _Old(_Kind.draft, gone: debtor),
      '여행을 떠나 환율을 정할 수 없어요',
      null,
    ),
  ];
  const stuck = {'떠남', '있음'};
  for (final (name, make, why, button) in cases) {
    testWidgets('무엇이 막고 누가 푸는지 말한다: $name', (tester) async {
      final h = await open(tester, make);
      expect(find.textContaining(why), findsOneWidget);
      expect(
        find.text('이 여행은 아직 정산할 수 없어요'),
        stuck.any(name.endsWith) ? findsOneWidget : findsNothing,
      );
      final buttons = find.byType(CustomButton);
      if (button == null) {
        expect(buttons, findsNothing);
      } else {
        expect(tester.widget<CustomButton>(buttons).text, button);
      }
      expect(find.text('정산할 경비가 없어요'), findsNothing);
      expect(find.textContaining('불러오지 못했어요'), findsNothing);
      for (final user in [writer, payer, debtor]) {
        expect(find.textContaining(user), findsNothing);
      }
      expect(h.writes, isEmpty);
    });
  }

  for (final (gone, can) in [(null, true), (debtor, false), (payer, false)]) {
    testWidgets('맞지 않는 경비는 모두 남아 있을 때만 지울 수 있다: $can, $gone', (tester) async {
      final h =
          (await tester.runAsync(() async {
            final fixture = _Old(_Kind.sum, gone: gone);
            await fixture.open();
            return fixture;
          }))!;
      final row = h.access.read.rows.single;
      expect(h.access.canDelete(row), can);
      expect(h.access.canEdit(row), isFalse);
    });
  }

  for (final user in [debtor, payer]) {
    testWidgets('계정을 지운 사람이 든 경비는 지우면 된다고 하지 않고, 거절되면 까닭을 말한다: $user', (
      tester,
    ) async {
      final h = await open(tester, () => _Old(_Kind.sum)..erased = user);
      expect(find.textContaining('정산할 수 있어요'), findsNothing);
      expect(find.textContaining('계정을 지운 멤버가 있던 경비면'), findsOneWidget);
      await press(tester, find.text('경비 열기'));
      await press(tester, find.text('삭제'));
      await tester.tap(find.text('삭제').last);
      await tester.pumpAndSettle();
      expect(h.writes.single.$2['p_command'], 'delete');
      expect(find.textContaining('서버가 지우지 않았어요'), findsOneWidget);
      expect(find.byType(ExpenseDetailScreen), findsOneWidget);
    });
  }

  testWidgets('맞지 않는 경비는 적은 사람이 경비를 열어 지우면 더는 막지 않는다', (tester) async {
    final h = await open(tester, () => _Old(_Kind.sum));
    await press(tester, find.text('경비 열기'));
    final edit = find.text('수정');
    expect(edit, findsNothing);
    await press(tester, find.text('삭제'));
    expect(h.writes, isEmpty);
    await tester.tap(find.text('삭제').last);
    await tester.pumpAndSettle();
    expect(h.writes.single.$1, 'save_expense_change');
    expect(h.writes.single.$2['p_command'], 'delete');
  });

  testWidgets('경비 탭에서 와서 이전 기록을 확인하면 정산 화면으로 돌아와 시작할 수 있다', (tester) async {
    final h = await open(tester, () => _Old(_Kind.record), fromTab: true);
    await press(tester, find.text('정산하기'));
    await press(tester, find.text('확인하기'));
    final confirm = find.text('나눈 금액 그대로 확정');
    // 긴 화면을 내리지 않아도 확인하는 자리가 보인다.
    expect(confirm.hitTestable(), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(h.writes.single.$1, 'review_expense');
    expect(h.writes.single.$2['p_decision'], 'ledger');
    expect(find.byType(AddExpenseScreen), findsNothing);
    expect(find.text('이 금액으로 정산하기').hitTestable(), findsOneWidget);
  });

  for (final (label, decision) in [
    ('기존 마감 유지', 'keep_closed'),
    ('미수납으로 다시 열기', 'reopen'),
  ]) {
    testWidgets('결제자가 예전 마감을 확인하고 돌아온다 · $label', (tester) async {
      final h = await open(tester, () => _Old(_Kind.closed, user: payer));
      await press(tester, find.text('확인하기'));
      expect(find.text(label).hitTestable(), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(h.writes.single.$2['p_decision'], decision);
      expect(find.byType(ExpenseDetailScreen), findsNothing);
      expect(find.textContaining('확인해야 해요'), findsNothing);
    });
  }

  testWidgets('금액을 확인한 뒤에도 남은 것은 결제자에게 넘어간다', (tester) async {
    await open(tester, () => _Old(_Kind.recordClosed));
    await press(tester, find.text('확인하기'));
    await tester.tap(find.text('나눈 금액 그대로 확정'));
    await tester.pumpAndSettle();
    expect(find.textContaining('결제자님이 돈을 받았는지 확인해야 해요'), findsOneWidget);
    expect(find.byType(CustomButton), findsNothing);
  });

  testWidgets('환율을 정하면 정산을 시작할 수 있다', (tester) async {
    final h = await open(tester, () => _Old(_Kind.draft));
    await press(tester, find.text('환율 정하기'));
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      '1300',
    );
    h.kind = _Kind.healthy;
    await tester.tap(find.text('확정'));
    await tester.pumpAndSettle();
    expect(h.writes.single.$1, 'finalize_expense_currency_draft');
    expect(find.text('이 금액으로 정산하기'), findsOneWidget);
  });

  testWidgets('시작한 정산에서는 받은 돈을 표시하지 못하는 까닭이 된다', (tester) async {
    final h = await open(
      tester,
      () => _Old(_Kind.draft, user: payer, stage: 'open'),
    );
    expect(find.textContaining('받은 돈을 표시할 수 없어요'), findsOneWidget);
    final button = find.widgetWithText(OutlinedButton, '받았어요');
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    expect(h.writes, isEmpty);
  });
}
