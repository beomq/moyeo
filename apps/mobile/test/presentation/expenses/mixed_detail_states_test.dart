import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_split_member_card.dart';

import '../../core/util/settlement_wire_test.dart' show Json, id, stamp;
import 'expense_mutation_fixture.dart';
import 'settlement_batch_fixture.dart';

// Only the debtor's 1025 remains outstanding when the batch opens.
class _MixedReceipt extends BatchFixture {
  _MixedReceipt({required super.user, required super.stage});
  @override
  Json get row {
    final data = super.row;
    data.addAll({
      'total_amount': 20.25,
      'amount_base': 2025,
      'split_type': 'custom',
    });
    data['ledger'].addAll({
      'original_amount_minor': '2025',
      'base_amount_minor': '2025',
    });
    data['expense_participants'].add({
      'id': id(51),
      'expense_id': mealId,
      'user_id': writer,
      'amount': 1000,
      'is_settled': true,
      'settled_at': stamp,
    });
    data['shares'].add({
      'user_id': writer,
      'amount_minor': '1000',
      'is_settled': true,
      'settled_at': stamp,
    });
    return data;
  }

  @override
  Future<http.Response> reply(http.Request req) async {
    final response = await super.reply(req);
    if (req.url.pathSegments.last != 'trip_settlement_snapshot') {
      return response;
    }
    final book = jsonDecode(response.body) as Json;
    book['confirmed_total_minor'] = book['shared_total_minor'] = '2025';
    book['balances'][0]['paid_minor'] = '2025';
    book['balances'].add({
      'user_id': writer,
      'paid_minor': '0',
      'owed_minor': '1000',
      'net_minor': '0',
    });
    return http.Response.bytes(
      utf8.encode(jsonEncode(book)),
      200,
      request: req,
      headers: response.headers,
    );
  }
}

void main() {
  for (final user in [writer, payer, debtor]) {
    for (final stage in [
      'pending',
      'open',
      'closed',
      'cancelling',
      'cancelled',
    ]) {
      testWidgets('mixed receipts $stage as $user', (tester) async {
        final h =
            (await tester.runAsync(
              () async => _MixedReceipt(user: user, stage: stage),
            ))!;
        await h.open();
        expect(h.access.read.byExpenseId[mealId]!.reasons, isEmpty);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.box,
            child: MaterialApp(
              theme: lightTheme,
              home: ExpenseDetailScreen(tripId: journey, expenseId: mealId),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Finder member(String name) =>
            find.widgetWithText(ExpenseSplitMemberCard, name);
        Finder within(String name, String text) =>
            find.descendant(of: member(name), matching: find.text(text));
        final editableReceipt = user == payer && !h.allocated;
        expect(find.text('USD 20.25'), findsOneWidget);
        expect(find.text('약 ₩2,025'), findsOneWidget);
        expect(within('작성자', 'KRW 1,000'), findsOneWidget);
        expect(within('동행인', 'KRW 1,025'), findsOneWidget);
        expect(
          within('작성자', '수납 취소'),
          editableReceipt ? findsOneWidget : findsNothing,
        );
        expect(
          within('동행인', '직접 수납 확인'),
          editableReceipt ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('수납 취소'),
          editableReceipt ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('직접 수납 확인'),
          editableReceipt ? findsOneWidget : findsNothing,
        );
        expect(
          within('동행인', h.allocated ? '건별 수납 아님' : '저장된 지분'),
          findsOneWidget,
        );
        expect(within('작성자', '직접 수납 완료'), findsOneWidget);
        expect(h.writes, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }
  }
}
