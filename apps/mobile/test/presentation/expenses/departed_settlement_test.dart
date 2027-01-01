import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';

import '../../core/util/settlement_wire_test.dart' show Json, id;
import 'expense_mutation_fixture.dart';

/// The standing trip after one of the two people of an open share left.
class _Fixture extends ExpenseFixture {
  bool knowsLeavers = false;
  _Fixture({super.user, super.warm, this.gone, this.meals = 1});
  final String? gone;
  final int meals;

  @override
  Future<http.Response> reply(http.Request req) async {
    final response = await super.reply(req);
    final op = req.url.pathSegments.last;
    if (!const {
      'trip_members',
      'list_trip_member_displays',
      'trip_settlement_snapshot',
      'trip_expense_page',
    }.contains(op)) {
      return response;
    }
    var body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body case final List<dynamic> people) {
      body = [
        for (final p in people)
          if ((p['user_id'] ?? p['id']) != gone) p,
      ];
    } else if (op == 'trip_expense_page') {
      final rows = (body as Json)['rows'] as List;
      body['rows'] = [
        rows.single,
        for (var i = 1; i < meals; i++)
          {
            // Every nested record names its expense, so all of them move.
            ...jsonDecode(jsonEncode(rows.single).replaceAll(mealId, id(100 + i)))
                as Json,
            'title': '저녁 식사',
          },
      ];
    } else {
      (body as Json).addAll({
        'public_count': meals,
        'visible_count': meals,
        'ledger_count': meals,
        if (knowsLeavers)
          'start': {
            'ready': true,
            'blockers': <String>[],
            'waiting_for': <Json>[],
            'not_counted': <String>[],
            'left_open': <Json>[],
          },
        if (gone != null) ...{
          'complete': false,
          'reasons': ['departed'],
        },
      });
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      response.statusCode,
      request: req,
      headers: response.headers,
    );
  }
}

Future<_Fixture> _opened(
  WidgetTester tester,
  _Fixture Function() make, {
  bool book = false,
}) async =>
    (await tester.runAsync(() async {
      final h = make();
      if (h.warm) {
        // 저장해 둔 여행과 첫 화면만 읽었다.
        await h.box
            .read(currentUserTripWorkspaceProvider(journey).notifier)
            .ensureHome();
        return h;
      }
      await h.open();
      if (book) {
        h.box.listen(settlementProvider(journey), (_, __) {});
        await h.box.read(settlementProvider(journey).notifier).loadAll();
      }
      return h;
    }))!;

Future<void> _board(WidgetTester tester, _Fixture Function() make) async {
  final h = await _opened(tester, make);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: TripExpensesTab(
            workspace: h.access.workspace,
            read: h.access.read,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _leave(
  WidgetTester tester,
  _Fixture Function() make,
) async {
  final h = await _opened(tester, make, book: true);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: MaterialApp(
        theme: lightTheme,
        home: Consumer(
          builder:
              (context, ref, _) => TextButton(
                onPressed: () => leaveTripWorkspace(context, ref, journey),
                child: const Text('open'),
              ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a departed payer is named by the expense, with what to do', (
    tester,
  ) async {
    await _board(tester, () => _Fixture(gone: payer));
    expect(find.textContaining("'점심 식사' 결제자"), findsOneWidget);
    expect(find.textContaining('다시 초대해 주세요'), findsOneWidget);
    expect(find.textContaining(payer), findsNothing);
  });

  testWidgets('a departed participant is named by the share', (tester) async {
    await _board(tester, () => _Fixture(gone: debtor));
    expect(find.textContaining("'점심 식사' 분담자"), findsOneWidget);
  });

  testWidgets('several expenses name the first and count the rest', (
    tester,
  ) async {
    await _board(tester, () => _Fixture(gone: debtor, meals: 3));
    expect(find.textContaining("'점심 식사' 외 2건"), findsOneWidget);
  });

  testWidgets('a member who may not invite is told whom to ask', (tester) async {
    await _board(tester, () => _Fixture(gone: payer)..writerRole = 'viewer');
    expect(find.textContaining('여행장에게'), findsOneWidget);
    expect(find.textContaining('다시 초대해 주세요'), findsNothing);
  });

  for (final (who, label) in [(debtor, '보낼 금액'), (payer, '받을 금액')]) {
    testWidgets('leaving with an open share warns and names the sum ($label)', (
      tester,
    ) async {
      await _leave(tester, () => _Fixture(user: who));
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.textContaining("'점심 식사'")),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.textContaining('$label ₩1,025')),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, '나가기'), findsOneWidget);
    });
  }

  for (final (knows, read, words) in [
    (false, true, '다시 들어올 때까지'),
    (true, true, '따로 해결할 돈으로 남을 수 있어요'),
    (true, false, '앱에서 정산하지 못할 수 있어요'),
  ]) {
    testWidgets('leaving says what this server does with the money: $words', (
      tester,
    ) async {
      await _leave(
        tester,
        () => _Fixture(user: debtor, warm: !read)..knowsLeavers = knows,
      );
      expect(find.textContaining(words), findsOneWidget);
    });
  }

  testWidgets('leaving after everything is received warns of nothing', (
    tester,
  ) async {
    await _leave(tester, () => _Fixture(user: debtor)..received = true);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('점심 식사'), findsNothing);
  });
}
