import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/data/models/trip_models.dart' show TripWorkspace;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/screens/settle_screen.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expenses_settlement_card.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import '../../core/util/settlement_wire_test.dart' show Json, id;
import '../../core/util/settlement_projection_test.dart' as projection;
import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';
import 'settlement_batch_fixture.dart';

class _BoardFixture extends ExpenseFixture {
  int confirmations = 0;
  int extras = 0;
  bool badBatch = false;
  bool partial = false;
  String currency = 'KRW';

  @override
  Json get row => projection.row(
    {writer: 10000, payer: 10000, debtor: 10000},
    id: mealId, payer: writer, currency: currency,
    kind: partial ? 'batch' : confirmations == 2 ? 'direct' : 'open',
    received: {if (!partial && confirmations >= 1) payer, if (!partial && confirmations == 2) debtor},
  )..addAll({'trip_id': journey, 'created_by': writer, 'title': '공동 식사',
    if (partial) ...{'batch_id': id(60), 'settlement_status': 'unsplit'}});

  @override
  Future<http.Response> reply(http.Request req) async {
    final response = await super.reply(req);
    if (currency == 'KWD' && req.url.pathSegments.last == 'trips') {
      final trip = jsonDecode(response.body) as Json;
      return http.Response.bytes(utf8.encode(jsonEncode({...trip, 'base_currency': currency})),
          200, request: req, headers: response.headers);
    }
    if (currency == 'KWD' && req.url.pathSegments.last == 'currency_catalog') {
      final entries = jsonDecode(response.body) as List;
      return http.Response.bytes(utf8.encode(jsonEncode([...entries,
        {'code':currency, 'exponent':3, 'active':true}])), 200,
        request: req, headers: response.headers);
    }
    if (req.url.pathSegments.last == 'trip_expense_page' && (extras > 0 || partial)) {
      final page = jsonDecode(response.body) as Json;
      final all = [row, if (partial)
        projection.row({writer: 10000}, payer: payer, id: id(40))
          ..addAll({'trip_id': journey, 'created_by': payer, 'waiting': true}),
        for (var i = 0; i < extras; i++)
        {...row, 'id': id(100 + i), 'title': '개인 경비 ${i + 1}',
          'ledger': null, 'visibility': 'private', 'usage_type': 'individual',
          'currency': 'USD', 'total_amount': 10.25, 'fx_rate': 1300.5,
          'amount_base': 13330, 'private_purchase': {'total_amount':'10.25','fx_rate':'1300.5'},
          'settlement_kind': 'not_required', 'expense_participants': [], 'shares': []}];
      final next = jsonDecode(req.body)['p_after_id'] != null;
      final rows = next ? all.skip(100).toList() : all.take(100).toList();
      page['rows'] = rows;
      page['next'] = !next && all.length > 100
          ? {'id': rows.last['id'], 'expense_date': rows.last['expense_date']} : null;
      return http.Response.bytes(utf8.encode(jsonEncode(page)), 200,
        request: req, headers: response.headers);
    }
    if (req.url.pathSegments.last != 'trip_settlement_snapshot') return response;
    final snap = jsonDecode(response.body) as Json;
    snap.addAll({
      if (currency == 'KWD') ...{'base_currency':currency, 'exponent':3},
      'visible_count': (partial ? 2 : 1) + extras,
      if (badBatch) 'active_batch': {'status': 'partial'},
      'public_count': partial ? 2 : 1, 'ledger_count': partial ? 2 : 1,
      'shared_total_minor': partial ? '40000' : '30000',
      'confirmed_total_minor': partial ? '40000' : '30000',
      'balances': [
        for (final (person, net) in [
          (writer, 20000 - confirmations * 10000),
          (payer, confirmations >= 1 ? 0 : -10000),
          (debtor, confirmations == 2 ? 0 : -10000),
        ]) {'user_id': person, 'paid_minor': person == writer ? '30000' : partial && person == payer ? '10000' : '0',
            'owed_minor': partial && person == writer ? '20000' : '10000', 'net_minor': '$net'},
      ],
    });
    if (partial) {
      final routes = [for (final (i, from) in [payer, debtor].indexed)
        {'transfer_id': id(70+i), 'from_user_id': from, 'to_user_id': writer,
          'amount_minor':'10000', 'received_at': i == 0 ? '2026-12-21T01:00:00Z' : null}];
      snap.addAll({
        'pending': {'expense_ids':[id(40)], 'expense_count':1, 'outstanding_minor':'10000'},
        'active_batch': {'trip_id':journey, 'batch_id':id(60), 'batch_version':'2',
          'status':'partial', 'base_currency':'KRW', 'exponent':0, 'expense_ids':[mealId],
          'expense_count':1,'transfers':routes,'remaining_transfers':[routes.last]},
      });
    }
    return http.Response.bytes(utf8.encode(jsonEncode(snap)), 200,
      request: req, headers: response.headers);
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  const path = String.fromEnvironment('BOARD_EVIDENCE');
  if (path.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('board-capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(path).create(recursive: true);
      await File('$path/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Widget _board(TripWorkspace workspace, Widget body) => Consumer(
  builder: (_, ref, _) => Scaffold(
    body: body,
    bottomNavigationBar: WorkspaceExpenses.addRow(ref, workspace),
  ),
);

Future<void> _mount(WidgetTester tester, ExpenseFixture h, {
  double width = 402, bool dark = false, double scale = 1, double keyboard = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 874);
  addTearDown(tester.view.reset);
  final read = h.access.read;
  final workspace = h.access.workspace.copyWith(
    members: [for (final m in h.access.workspace.members)
      m.id == writer ? m : m.copyWith(name: '동행인')],
    expenses: [for (final row in read.rows) row.expense],
  );
  await tester.pumpWidget(UncontrolledProviderScope(container: h.box,
    child: MaterialApp(theme: (dark ? darkTheme : lightTheme).copyWith(
      platform: width == 402 ? TargetPlatform.iOS : TargetPlatform.android),
      home: RepaintBoundary(key: const ValueKey('board-capture'),
        child: MediaQuery(data: MediaQueryData(size: Size(width, 874),
          padding: EdgeInsets.only(bottom: keyboard == 0 ? 34 : 0),
          viewInsets: EdgeInsets.only(bottom: keyboard),
          textScaler: TextScaler.linear(scale)),
          child: _board(workspace, TripExpensesTab(workspace: workspace, read: read))))),
  ));
  await tester.pumpAndSettle();
}

bool _separateAction(WidgetTester tester, String phase) {
  final list = find.byType(CustomScrollView);
  final viewport = tester.getRect(list);
  final add = find.byTooltip('경비 추가');
  final button = tester.getRect(add);
  final visible = [
    for (final text in ['USD \$10.25', '약 ₩13,331'])
      for (final e in find.text(text).evaluate())
        tester.getRect(find.byWidget(e.widget)).intersect(viewport),
  ].where((r) => !r.isEmpty).toList();
  final covered = visible.where((r) => r.overlaps(button)).length;
  debugPrint('board $phase viewBottom=${viewport.bottom} addTop=${button.top} '
      'visibleAmounts=${visible.length} covered=$covered');
  expect(button.shortestSide, greaterThanOrEqualTo(44));
  expect(add.hitTestable(), findsOneWidget);
  return viewport.bottom <= button.top && covered == 0;
}

// Navigator absorbs further pointers after a push. Exercise reentrancy at
// the live button callback, separately from the real touch path.
void _pressTwiceBeforeFrame(VoidCallback onPressed, VoidCallback checkPush) {
  var delivered = 0;
  void press() {
    onPressed();
    delivered++;
  }

  press();
  checkPush();
  press();
  expect(delivered, 2);
}

void main() {
  setUpAll(() async {
    final fonts = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await fonts.load();
    await (FontLoader('MaterialIcons')..addFont(
      File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView),
    )).load();
  });
  testWidgets('partial batch never rematches a newly pending opposite share', (tester) async {
    final h = (await tester.runAsync(() async {
      final f = _BoardFixture()..partial = true..confirmations = 1;
      await f.open();
      return f;
    }))!;
    await _mount(tester, h);
    expect(find.text('내가 받을 돈'), findsOneWidget);
    expect(find.text('10,000원'), findsOneWidget);
    expect(find.text('그 뒤에 적은 경비 1건'), findsOneWidget);
    expect(find.text('동행인 (2)에게서'), findsOneWidget);
    expect(find.textContaining('동행인 (1)에게서'), findsNothing);
    expect(find.text('정산 전 (2)'), findsOneWidget);
  });
  testWidgets('non-KRW board keeps currency code and all three minor places', (tester) async {
    final h = (await tester.runAsync(() async => _BoardFixture()))!..currency = 'KWD';
    await h.open();
    await _mount(tester, h);
    final card = find.byType(ExpensesSettlementCard);
    expect(find.descendant(of: card, matching: find.text('20.000 KWD')), findsOneWidget);
  });
  testWidgets('two confirmations and reversals keep gross but change my net', (tester) async {
    final h = (await tester.runAsync(() async => _BoardFixture()))!;
    await h.open();
    // Check the fully received revision first: an unchanged original credit
    // here is a money regression, independently of currency-label styling.
    for (final n in [2, 0, 1, 2, 1, 0]) {
      h.confirmations = n;
      h.revision++;
      await h.box.read(currentUserTripWorkspaceProvider(journey).notifier)
        .refreshSections(expenseSection);
      await _mount(tester, h);
      final card = find.byType(ExpensesSettlementCard);
      final lines = tester.widgetList<Text>(find.descendant(of: card,
        matching: find.byType(Text))).map((w) => w.data ?? '').join(' | ');
      expect(h.access.read.projection!.balances[writer]!.netMinor,
        BigInt.from(20000 - n * 10000));
      if (n == 2) {
        expect(lines.replaceAll(',', ''), isNot(contains('20000')));
      }
      final balance = ['20,000원', '10,000원', '주고받을 돈이 없어요'][n];
      expect(lines, contains(balance));
      if (n == 0) {
        expect(lines, contains('동행인 (1)'));
        expect(lines, contains('동행인 (2)'));
      }
      for (final filter in ['정산 전 (', '정산 완료 (', '전체 (']) {
        await tester.tap(find.textContaining(filter));
        await tester.pumpAndSettle();
        expect(find.descendant(of: card, matching: find.text(balance)), findsOneWidget);
      }
    }
  });
  testWidgets('page and malformed refresh cannot substitute a visible sum', (tester) async {
    final h = (await tester.runAsync(() async {
      final f = _BoardFixture()..extras = 100;
      await f.open();
      await f.box.read(settlementProvider(journey).notifier).retry();
      return f;
    }))!;
    expect(h.access.read.complete, isFalse);
    await _mount(tester, h);
    expect(find.text('20,000원'), findsOneWidget);
    h.badBatch = true;
    await tester.runAsync(() => h.box.read(settlementProvider(journey).notifier).retry());
    await _mount(tester, h);
    expect(find.textContaining('묶음 정산 내역을 불러오지 못했어요.'), findsOneWidget);
    expect(find.text('내가 받을 돈'), findsNothing);
    expect(find.text('주고받을 돈이 없어요'), findsNothing);
  });
  testWidgets('viewer sees only remaining batch routes, and history after reentry', (tester) async {
    final previous = WidgetController.hitTestWarningShouldBeFatal;
    addTearDown(() => WidgetController.hitTestWarningShouldBeFatal = previous);
    WidgetController.hitTestWarningShouldBeFatal = true;
    final h = (await tester.runAsync(() async {
      final f = BatchFixture(user: payer, stage: 'open');
      await f.open();
      return f;
    }))!;
    await _mount(tester, h);
    expect(find.text('1,025원'), findsOneWidget);
    expect(find.byTooltip('경비 추가'), findsNothing);
    final label = find.text('정산하기');
    final navigator = Navigator.of(tester.element(label));
    final pages = find.byType(SettleScreen, skipOffstage: false);
    expect(navigator.canPop(), isFalse);
    for (final doublePress in [false, true]) {
      expect(label.hitTestable(), findsOneWidget);
      if (doublePress) {
        final button = tester.widget<PressInk>(
          find.ancestor(of: label, matching: find.byType(PressInk)),
        );
        _pressTwiceBeforeFrame(button.onTap!, () {
          expect(navigator.canPop(), isTrue);
          expect(pages, findsNothing);
        });
      } else {
        await tester.tap(label);
      }
      await tester.pumpAndSettle();
      expect(pages, findsOneWidget);
      expect(find.text('받았어요'), findsOneWidget);
      expect(h.writes, isEmpty);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(pages, findsNothing);
      expect(navigator.canPop(), isFalse);
      expect(label.hitTestable(), findsOneWidget);
      expect(h.writes, isEmpty);
    }
    h.stage = 'closed';
    await h.box.read(currentUserTripWorkspaceProvider(journey).notifier).refreshSections(expenseSection);
    await _mount(tester, h);
    expect(find.text('주고받을 돈이 없어요'), findsOneWidget);
    expect(find.textContaining('에게서'), findsNothing);
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(find.text('정산이 끝났어요'), findsOneWidget);
    await tester.tap(find.text('지난 정산'));
    await tester.pumpAndSettle();
    expect(find.text('지난 정산 · 정산 완료'), findsOneWidget);
    expect(h.writes, isEmpty);
  });
  testWidgets('two rapid add taps push only one real expense form', (tester) async {
    final h = (await tester.runAsync(() async => _BoardFixture()))!;
    await h.open();
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => RepaintBoundary(key: const ValueKey('board-capture'),
        child: _board(h.access.workspace, TripExpensesTab(workspace: h.access.workspace, read: h.access.read)))),
      GoRoute(path: '/trips/:id/expense/add', builder: (_, state) =>
        AddExpenseScreen(tripId: state.pathParameters['id']!)),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: h.box,
      child: MaterialApp.router(theme: lightTheme, routerConfig: router)));
    await tester.pumpAndSettle();
    final add = find.byTooltip('경비 추가');
    final forms = find.byType(AddExpenseScreen, skipOffstage: false);
    for (final doublePress in [false, true]) {
      expect(add.hitTestable(), findsOneWidget);
      if (doublePress) {
        final button = tester.widget<PressInk>(
          find.descendant(of: add, matching: find.byType(PressInk)),
        );
        final info = router.routeInformationProvider;
        late final RouteInformation firstPush;
        _pressTwiceBeforeFrame(button.onTap!, () {
          firstPush = info.value;
          expect(firstPush.uri.path, '/trips/$journey/expense/add');
          expect(forms, findsNothing);
        });
        expect(info.value, same(firstPush));
      } else {
        await tester.tap(add);
        await tester.tap(add);
      }
      await tester.pumpAndSettle();
      expect(forms, findsOneWidget);
      expect(h.writes, isEmpty);
      router.pop();
      await tester.pumpAndSettle();
      expect(forms, findsNothing);
      expect(router.canPop(), isFalse);
      expect(add.hitTestable(), findsOneWidget);
      expect(h.writes, isEmpty);
    }
    expect(_separateAction(tester, 'reentry'), isTrue);
    await _capture(tester, 'reentry');
    expect(h.writes, isEmpty);
  });
  testWidgets('loading and failed catalog hide old balances until a successful retry', (tester) async {
    final h = (await tester.runAsync(() async => _BoardFixture()))!;
    await h.open();
    await tester.pumpWidget(UncontrolledProviderScope(container: h.box,
      child: MaterialApp(theme: lightTheme, home: _board(h.access.workspace,
        WorkspaceExpenses(workspace: h.access.workspace)))));
    await tester.pumpAndSettle();
    expect(find.text('20,000원'), findsOneWidget);
    h.page = Completer<void>();
    final controller = h.box.read(settlementProvider(journey).notifier);
    final reading = controller.retry();
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget,
      reason: 'read=${h.box.read(settlementProvider(journey))}; '
          'surface=${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(' | ')}');
    expect(find.text('내가 받을 돈'), findsNothing);
    h.page!.complete();
    await reading;
    h.catalogUnavailable = true;
    await controller.retry();
    await tester.pumpAndSettle();
    expect(find.text('경비를 불러오지 못했어요. 다시 시도'), findsOneWidget);
    expect(find.text('주고받을 돈이 없어요'), findsNothing);
    expect(find.byTooltip('경비 추가'), findsNothing);
    h.catalogUnavailable = false;
    await tester.tap(find.text('경비를 불러오지 못했어요. 다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('20,000원'), findsOneWidget);
  });
  for (final width in [320.0, 390.0, 402.0, 768.0]) {
    for (final dark in [false, true]) {
      testWidgets('last expense above add $width dark=$dark', (tester) async {
        final h = (await tester.runAsync(() async {
          final h = _BoardFixture()..extras = 15;
          await h.open();
          return h;
        }))!;
        await _mount(tester, h, width: width, dark: dark,
          keyboard: width == 390 && dark ? 300 : 0,
          scale: width == 402 ? 1 : 1.35);
        final key = '${width.toInt()}-${dark ? 'dark' : 'light'}';
        await _capture(tester, '$key-top');
        final positions = <bool>[_separateAction(tester, '$key-top')];
        final scroll = find.byType(CustomScrollView);
        final state = tester.state<ScrollableState>(find.descendant(of: scroll,
          matching: find.byType(Scrollable)).first);
        state.position.jumpTo(state.position.maxScrollExtent / 2);
        await tester.pumpAndSettle();
        await _capture(tester, '$key-middle');
        positions.add(_separateAction(tester, '$key-middle'));
        await tester.fling(find.byType(CustomScrollView), const Offset(0, -2500), 5000);
        await tester.pumpAndSettle();
        await _capture(tester, '$key-end');
        positions.add(_separateAction(tester, '$key-end'));
        final last = find.ancestor(of: find.text('개인 경비 15'), matching: find.byType(ExpenseItemCard));
        expect(find.descendant(of: last, matching: find.text('약 ₩13,331')), findsOneWidget);
        expect(tester.getBottomRight(last).dy,
          lessThan(tester.getTopLeft(find.byTooltip('경비 추가')).dy));
        expect(positions, [true, true, true]);
      });
    }
  }
  testWidgets('short non-scrolling board reserves the add area', (tester) async {
    final h = (await tester.runAsync(() async => _BoardFixture()))!..extras = 1;
    await h.open();
    await _mount(tester, h);
    final position = tester.state<ScrollableState>(find.descendant(of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable)).first).position;
    expect(position.maxScrollExtent, 0);
    expect(find.text('약 ₩13,331').hitTestable(), findsOneWidget);
    await _capture(tester, 'short');
    expect(_separateAction(tester, 'short'), isTrue);
  });
}
