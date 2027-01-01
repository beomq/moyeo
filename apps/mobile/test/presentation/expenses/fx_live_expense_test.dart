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
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/global_currency/currency_display.dart';

import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';

class _Expense extends ExpenseFixture {
  _Expense(this.original, this.rate, this.base, this.kind) {
    legacy = kind == 'missing';
  }

  final String original;
  final String rate;
  final int base;
  final String kind;
  String get code => original.split(' ').first;
  String get major => original.split(' ').last;

  @override
  Map<String, dynamic> get row {
    final data = super.row;
    data.addAll({
      'currency': code,
      'total_amount': num.parse(major),
      'amount_base': base,
      'fx_rate': double.parse(rate),
    });
    data['expense_participants'][0]['amount'] = base;
    if (legacy) return data;
    data['shares'][0]['amount_minor'] = '$base';
    final ledger = data['ledger'] as Map<String, dynamic>;
    ledger.addAll({
      'original_currency': code,
      'original_amount_minor': major.replaceAll('.', ''),
      'base_amount_minor': '$base',
      'fx_to_base': rate,
      'fx_kind': kind,
    });
    if (kind != 'reference') {
      for (final key in ['provider', 'quoted_at', 'rate_date', 'fetched_at']) {
        ledger[key] = null;
      }
    }
    return data;
  }

  @override
  Future<http.Response> reply(http.Request req) async {
    final response = await super.reply(req);
    final op = req.url.pathSegments.last;
    if (op != 'currency_catalog' && op != 'trip_settlement_snapshot') {
      return response;
    }
    final data = jsonDecode(response.body);
    if (op == 'currency_catalog') {
      data.add({'code': 'JPY', 'exponent': 0, 'active': true});
    } else {
      data['confirmed_total_minor'] = data['shared_total_minor'] = '$base';
      final balances = data['balances'];
      balances[0]['paid_minor'] = balances[0]['net_minor'] = '$base';
      balances[1]['owed_minor'] = '$base';
      balances[1]['net_minor'] = '-$base';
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

  test('won label survives overflow of the optional numeric value', () {
    final display = ApproximateCurrencyDisplay.fromWonSnapshot(
      originalAmountMinor: BigInt.from(10).pow(312) + BigInt.one,
      originalExponent: 2,
      fx: FxSnapshot.manualActual(rate: '1'),
    );
    expect(display.amount, isNull);
    expect(display.isAvailable, isTrue);
    expect(display.label, '약 ₩10${',000' * 102},001');
  });

  test('a missing source exponent is not inferred from the base', () {
    final display = ApproximateCurrencyDisplay.fromWonSnapshot(
      originalAmountMinor: BigInt.from(350),
      originalExponent: null,
      fx: FxSnapshot.manualActual(rate: '9.3001'),
    );
    expect(display.isAvailable, isFalse);
    expect(display.label, 'KRW 환산 정보 없음');
  });

  for (final (original, rate, base, kind, expected) in [
    ('JPY 350', '9.3001', 3255, 'manual_actual', '약 ₩3,256'),
    ('USD 10.25', '1300.5', 13330, 'reference', '약 ₩13,331'),
    ('JPY 350', '9.3', 3255, 'reference', '약 ₩3,255'),
    ('USD 10.25', '1300.0000000000000001', 13325, 'manual_actual', '약 ₩13,326'),
    (
      'USD 1.00',
      '9007199254740993.01',
      9007199254740993,
      'reference',
      '약 ₩9,007,199,254,740,994',
    ),
    ('JPY 350', '1', 3255, 'legacy_unknown', 'KRW 환산 정보 없음'),
    ('JPY 350', '1', 3255, 'missing', null),
    ('KRW 350', '1', 350, 'same_currency', null),
  ]) {
    for (final dark in [false, true]) {
      testWidgets('$original × $rate $kind list → detail → list dark=$dark', (
        tester,
      ) async {
        final h =
            (await tester.runAsync(
              () async => _Expense(original, rate, base, kind),
            ))!;
        await h.open();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder:
                  (_, __) => Scaffold(
                    body: WorkspaceExpenses(workspace: h.access.workspace),
                  ),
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
            child: RepaintBoundary(
              key: const ValueKey('live'),
              child: MaterialApp.router(
                debugShowCheckedModeBanner: false,
                theme: dark ? darkTheme : lightTheme,
                routerConfig: router,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final labels = <String?>[];
        for (final step in ['list', 'detail', 'back']) {
          final detail = step == 'detail';
          final surface = find.byType(
            detail ? ExpenseDetailScreen : ExpenseItemCard,
          );
          expect(surface, findsOneWidget);
          final texts =
              tester
                  .widgetList<Text>(
                    find.descendant(of: surface, matching: find.byType(Text)),
                  )
                  .map((text) => text.data)
                  .whereType<String>();
          if (h.legacy) {
            expect(texts.any((s) => s.startsWith('이전 기록')), isTrue);
          } else {
            expect(texts, contains(original));
            if (detail) {
              final stored = switch (base) {
                3255 => '3,255',
                13330 => '13,330',
                13325 => '13,325',
                9007199254740993 => '9,007,199,254,740,993',
                _ => '$base',
              };
              expect(texts, contains('KRW $stored'));
            }
          }
          final estimates = texts.where(
            (s) => s.startsWith('약 ') || s == 'KRW 환산 정보 없음',
          );
          expect(estimates.length, lessThanOrEqualTo(1));
          labels.add(estimates.singleOrNull);
          if (step == 'back') break;
          await _capture(
            tester,
            '$kind-$rate-${dark ? "dark" : "light"}-$step',
          );
          await tester.tap(detail ? find.byIcon(Icons.arrow_back) : surface);
          await tester.pumpAndSettle();
        }
        expect(h.writes, isEmpty);
        if (!h.legacy) {
          final row = h.access.read.byExpenseId[mealId]!;
          expect(row.ledger!.fx.rate, rate);
          expect(row.ledger!.baseAmountMinor, BigInt.from(base));
          expect(row.shares.single.amountMinor, BigInt.from(base));
        }
        expect(labels, [expected, expected, expected]);
      });
    }
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  const dir = String.fromEnvironment('LIVE_EXPENSE_UI');
  if (dir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('live')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(dir).create(recursive: true);
    await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}
