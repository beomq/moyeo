import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_member_card.dart';

import '../../core/util/settlement_wire_test.dart' show Json, id, stamp;
import 'expense_mutation_fixture.dart';

class _Names extends ExpenseFixture {
  _Names(this.reversed) : super(user: payer);
  final bool reversed;
  String? confirmed;
  List<String> get people => reversed ? [writer, debtor] : [debtor, writer];
  int amount(String who) => who == debtor ? 500 : 525;

  @override
  Json get row =>
      super.row..addAll({
        'settlement_kind': 'open',
        'settlement_status': 'unsettled',
        'shares': [
          for (final who in people)
            {
              'user_id': who,
              'amount_minor': '${amount(who)}',
              'is_settled': confirmed == who,
              'settled_at': confirmed == who ? stamp : null,
            },
        ],
        'expense_participants': [
          for (final who in people)
            {
              'id': id(who == debtor ? 5 : 6),
              'expense_id': mealId,
              'user_id': who,
              'amount': amount(who),
              'is_settled': confirmed == who,
              'settled_at': confirmed == who ? stamp : null,
            },
        ],
      });

  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    if (op == 'set_direct_receipt') {
      confirmed = jsonDecode(req.body)['p_user_id'] as String;
    }
    final response = await super.reply(req);
    if (!{
      'trip_settlement_snapshot',
      'trip_members',
      'list_trip_member_displays',
    }.contains(op)) {
      return response;
    }
    dynamic data = jsonDecode(response.body);
    if (op == 'trip_settlement_snapshot') {
      data['balances'] = [
        {
          'user_id': payer,
          'paid_minor': '1025',
          'owed_minor': '0',
          'net_minor': '${1025 - (confirmed == null ? 0 : amount(confirmed!))}',
        },
        for (final who in people)
          {
            'user_id': who,
            'paid_minor': '0',
            'owed_minor': '${amount(who)}',
            'net_minor': '${confirmed == who ? 0 : -amount(who)}',
          },
      ];
    } else if (op == 'trip_members') {
      data.add({'user_id': id(9), 'role': 'viewer', 'status': 'accepted'});
      if (reversed) data = (data as List).reversed.toList();
    } else {
      for (final entry in data) {
        entry['name'] =
            entry['id'] == payer
                ? '결제자'
                : entry['id'] == debtor
                ? ' 동명이인 '
                : '동명이인';
      }
      data.add({'id': id(9), 'name': ' 결제자 '});
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      200,
      headers: response.headers,
      request: req,
    );
  }
}

void main() {
  for (final reversed in [false, true]) {
    testWidgets(
      'board and detail identify the same recipient, reversed=$reversed',
      (tester) async {
        final h = (await tester.runAsync(() async => _Names(reversed)))!;
        await h.open();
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
            child: MaterialApp.router(theme: lightTheme, routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        for (final (n, value) in [(1, 500), (2, 525)]) {
          final route = find.text('From. 동명이인 ($n) (받기)');
          expect(route, findsOneWidget);
          expect(
            find.descendant(
              of: find.ancestor(of: route, matching: find.byType(Wrap)).first,
              matching: find.text('₩$value'),
            ),
            findsOneWidget,
          );
        }
        final card = find.byType(ExpenseItemCard);
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pumpAndSettle();
        Finder inRow(int n, String text) => find.descendant(
          of: find.widgetWithText(ExpenseSplitMemberCard, '동명이인 ($n)'),
          matching: find.text(text),
        );
        expect(inRow(1, 'KRW 500'), findsOneWidget);
        expect(inRow(2, 'KRW 525'), findsOneWidget);
        expect(find.textContaining('결제인: 결제자 (1)'), findsOneWidget);
        expect(find.textContaining(debtor), findsNothing);
        expect(find.textContaining(writer), findsNothing);
        final selected = reversed ? 1 : 2;
        final other = 3 - selected;
        final receipt = inRow(selected, '직접 수납 확인');
        await tester.ensureVisible(receipt);
        await tester.tap(receipt);
        await tester.pumpAndSettle();
        expect(h.writes.single.$1, 'set_direct_receipt');
        expect(
          h.writes.single.$2['p_user_id'],
          selected == 1 ? debtor : writer,
        );
        expect(h.writes.single.$2['p_received'], true);
        expect(inRow(selected, '수납 취소'), findsOneWidget);
        expect(inRow(other, '직접 수납 확인'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }
}
