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
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';

import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';

class _WrongRates extends TripDashboardViewModel {
  @override
  TripDashboardState build(String arg) => const TripDashboardState(
    userBaseCurrency: 'EUR',
    rates: {'USD': 2, 'JPY': 100, 'KRW': 2000},
  );
}

class _Purchase extends ExpenseFixture {
  _Purchase(this.code, this.major, this.rate, this.base, this.source);

  final String code, major, rate, source;
  final int base;
  int pages = 0;
  final unexpected = <String>[];

  @override
  Map<String, dynamic> get row => {
    ...super.row,
    'title': '2002',
    'visibility': 'private',
    'usage_type': 'individual',
    'paid_by': writer,
    'currency': code,
    'total_amount': num.parse(major),
    'fx_rate': double.parse(rate),
    'amount_base': base,
    'ledger': null,
    'shares': [],
    'expense_participants': [],
    'settlement_kind': 'not_required',
    if (source != 'legacy')
      'private_purchase': {
        'total_amount': major,
        if (source != 'missing') 'fx_rate': source == 'bad' ? '1e3' : rate,
      },
  };

  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    if (op == 'trip_expense_page') pages++;
    late final http.Response response;
    try {
      if (op == 'expenses') fail('unexpected compatibility fetch');
      response = await super.reply(req);
    } catch (error) {
      unexpected.add('$op: $error');
      rethrow;
    }
    if (op != 'trip_settlement_snapshot' && op != 'currency_catalog') {
      return response;
    }
    final data = jsonDecode(response.body);
    if (op == 'currency_catalog') {
      data.add({'code': 'JPY', 'exponent': 0, 'active': true});
    } else {
      data['public_count'] = data['ledger_count'] = 0;
      data['confirmed_total_minor'] = data['shared_total_minor'] = '0';
      data['balances'] = [];
    }
    return http.Response(
      jsonEncode(data),
      200,
      request: req,
      headers: response.headers,
    );
  }
}

void main() {
  setUpAll(() async {
    final font = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await font.load();
    final icons = FontLoader('MaterialIcons')..addFont(
      File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView),
    );
    await icons.load();
  });

  const absent = 'KRW 환산 정보 없음';
  for (final (code, major, rate, base, source, expected) in [
    ('USD', '10.25', '1300.5', 13330, 'actual', '약 ₩13,331'),
    ('USD', '10.25', '1300', 13325, 'actual', '약 ₩13,325'),
    ('JPY', '100', '9.3001', 930, 'actual', '약 ₩931'),
    ('JPY', '100', '9.3', 930, 'actual', '약 ₩930'),
    ('USD', '1', '100000.000000000001', 100000, 'actual', '약 ₩100,001'),
    ('USD', '10.25', '1', 10, 'legacy', absent),
    ('USD', '10.25', '1300.5', 13330, 'missing', absent),
    ('JPY', '100', '9.3', 930, 'bad', absent),
  ]) {
    for (final wrong in [false, true]) {
      testWidgets('private $code $rate $source wrong=$wrong', (tester) async {
        final h =
            (await tester.runAsync(
              () async => _Purchase(code, major, rate, base, source),
            ))!;
        await h.open();
        final workspace = h.access.workspace;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder:
                  (_, __) =>
                      Scaffold(body: WorkspaceExpenses(workspace: workspace)),
            ),
            GoRoute(
              path: AppRoutes.expenseDetail(journey, mealId),
              builder:
                  (_, __) =>
                      ExpenseDetailScreen(tripId: journey, expenseId: mealId),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.box,
            child: ProviderScope(
              overrides: [
                if (wrong)
                  tripDashboardViewModelProvider.overrideWith(_WrongRates.new),
              ],
              child: RepaintBoundary(
                key: const ValueKey('purchase'),
                child: MaterialApp.router(
                  debugShowCheckedModeBanner: false,
                  theme: wrong ? darkTheme : lightTheme,
                  routerConfig: router,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final labels = <String>[];
        final card = find.byType(ExpenseItemCard);
        final pages = h.pages;
        for (final step in ['list', 'detail', 'back', 'reload']) {
          if (step == 'reload') {
            expect(h.pages, pages);
            await h.box.read(settlementProvider(journey).notifier).retry();
            await tester.pumpAndSettle();
            expect(h.pages, pages + 1);
          }
          final detail = step == 'detail';
          final surface = detail ? find.byType(ExpenseDetailScreen) : card;
          expect(surface, findsOneWidget);
          if (!detail) {
            expect(
              tester.widget<ExpenseItemCard>(card).rates?['USD'],
              wrong ? 2 : null,
            );
          }
          final texts =
              tester
                  .widgetList<Text>(
                    find.descendant(of: surface, matching: find.byType(Text)),
                  )
                  .map((text) => text.data)
                  .whereType<String>();
          expect(texts, contains('2002'));
          expect(
            texts,
            contains(switch (major) {
              '100' => 'JPY ¥100',
              '1' => r'USD $1.00',
              _ => r'USD $10.25',
            }),
          );
          expect(
            texts.any((text) => text.contains(rate) && rate.length > 5),
            isFalse,
          );
          labels.add(
            texts.singleWhere((s) => s.startsWith('약 ') || s == absent),
          );
          if (rate == '1300.5' || rate == '9.3001') {
            await _capture(tester, '$code-$source-$wrong-$step');
          }
          if (step == 'list' || detail) {
            await tester.tap(detail ? find.byIcon(Icons.arrow_back) : card);
            await tester.pumpAndSettle();
          }
        }
        final read = h.access.read;
        expect(read.rows.single.expense.amountBase, base);
        expect(read.rows.single.shares, isEmpty);
        expect(read.ledgers, isEmpty);
        expect(read.snapshot.sharedTotalMinor, BigInt.zero);
        h.deleted = true;
        h.box.read(h.session.notifier).state = WorkspaceViewerIdentity(
          userId: debtor,
          generation: 2,
        );
        await h.open();
        await tester.pumpAndSettle();
        expect(h.unexpected, isEmpty);
        expect(h.access.read.rows, isEmpty);
        expect(read.current, isFalse);
        expect(find.text('2002'), findsNothing);
        expect(find.text(expected), findsNothing);
        expect(h.writes, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(labels, List.filled(4, expected));
      });
    }
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  const dir = String.fromEnvironment('PRIVATE_FX_UI');
  if (dir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('purchase')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(dir).create(recursive: true);
    await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}
