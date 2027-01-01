import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_budget_card.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_list_view.dart';
import 'package:moyeo/presentation/workspace/viewmodels/public_expense_totals.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

import '../expenses/expense_mutation_fixture.dart';

class _Deposit extends ExpenseFixture {
  _Deposit(String note, {this.shared = false, this.kind = 'not_required'}) {
    memo = note;
  }
  final bool shared;
  final String kind;

  @override
  Map<String, dynamic> get row =>
      super.row..addAll({'schedule_id': schedule.id, 'settlement_kind': kind});

  @override
  Future<http.Response> reply(http.Request request) async {
    final response = await super.reply(request);
    if (shared || request.url.pathSegments.last != 'trip_settlement_snapshot') {
      return response;
    }
    return http.Response.bytes(
      utf8.encode(
        jsonEncode({
          ...jsonDecode(response.body),
          'shared_total_minor': '0',
          'balances': [],
        }),
      ),
      200,
      headers: response.headers,
      request: request,
    );
  }
}

void _expectReadable(Color ink, Color fill, String label) {
  final a = ink.computeLuminance() + .05;
  final b = fill.computeLuminance() + .05;
  expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5), reason: label);
}

void main() {
  for (final theme in [lightTheme, darkTheme]) {
    for (final status in ['pending', 'completed']) {
      testWidgets('공금 상태와 걷은 금액 대비 · $status · ${theme.brightness.name}', (
        tester,
      ) async {
        final h =
            (await tester.runAsync(
              () async => _Deposit(
                jsonEncode({
                  'paymentType': 'common',
                  'isDeposit': true,
                  'isRequest': true,
                  'requestStatus': status,
                }),
              ),
            ))!;
        await h.open();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.box,
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: DashboardBudgetCard(workspace: h.access.workspace),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final card = find.byType(DashboardBudgetCard);
        final surface = tester.element(card).colors.surface;
        for (final label in [
          status == 'pending' ? '회비 미입금' : '0% 사용됨',
          '총무 설정',
        ]) {
          final text = find.text(label);
          final box = find.ancestor(
            of: text,
            matching: find.byType(DecoratedBox),
          );
          final fill = tester.widget<DecoratedBox>(box.first).decoration;
          _expectReadable(
            tester.widget<Text>(text).style!.color!,
            Color.alphaBlend((fill as BoxDecoration).color!, surface),
            label,
          );
        }
        final totals = tester.widget<RichText>(
          find.textContaining('걷은 공금', findRichText: true),
        );
        final caption =
            totals.text.getSpanForPosition(
              TextPosition(offset: totals.text.toPlainText().length - 1),
            )!;
        _expectReadable(caption.style!.color!, surface, caption.toPlainText());
      });
    }
  }

  const spend = ('1025', 'USD 10.25', '0');
  const pending = ('0', null, '0');
  const collected = ('0', null, '1025');
  for (final (metadata, expected) in <
    (Map<String, dynamic>, (String, String?, String)?)
  >[
    (
      {'isDeposit': true, 'isRequest': true, 'requestStatus': 'pending'},
      pending,
    ),
    (
      {'isDeposit': 'true', 'isRequest': true, 'requestStatus': 'pending'},
      pending,
    ),
    (
      {'isDeposit': 'TRUE', 'isRequest': 'true', 'requestStatus': 'sent'},
      pending,
    ),
    (
      {'isDeposit': 'True', 'isRequest': 'true', 'requestStatus': 'completed'},
      collected,
    ),
    (
      {'isDeposit': 'true', 'isRequest': true, 'requestStatus': 'unverified'},
      null,
    ),
    ({'isDeposit': 'true', 'isRequest': false}, collected),
    ({'isDeposit': false, 'isRequest': false}, spend),
    ({'isDeposit': 'FALSE', 'isRequest': 'false'}, spend),
    ({}, spend),
    (
      {'isDeposit': false, 'isRequest': 'true', 'requestStatus': 'completed'},
      null,
    ),
    ({'isDeposit': 'false', 'isRequest': true}, null),
    ({'requestStatus': 'pending'}, null),
    ({'isDeposit': ' true '}, null),
    ({'isDeposit': null}, null),
    ({'isDeposit': 1}, null),
    ({'isDeposit': {}}, null),
  ]) {
    test('public deposit ${jsonEncode(metadata)}', () async {
      final h = _Deposit(jsonEncode({'paymentType': 'common', ...metadata}));
      await h.open();
      expect(h.access.read.projection!.reasons, isEmpty);
      final t = h.box.read(publicExpenseTotalsProvider(journey));
      expect(
        t == null
            ? null
            : ('${t.spent}', t.principal(schedule.id), '${t.deposits}'),
        expected,
      );
    });
  }
  for (final (note, amount) in [
    ('버스 이용', 'USD 10.25'),
    ('{"isDeposit":true', null),
  ]) {
    test('legacy text versus malformed financial metadata: $note', () async {
      final h = _Deposit(note, shared: true, kind: 'open');
      await h.open();
      expect(h.access.read.projection!.reasons, isEmpty);
      final t = h.box.read(publicExpenseTotalsProvider(journey));
      expect(t?.principal(schedule.id), amount);
      expect(t == null, amount == null);
    });
  }
  test(
    'a shared ledger cannot be turned into a deposit by text metadata',
    () async {
      final h = _Deposit(
        '{"paymentType":"personal","isDeposit":"true","isRequest":false}',
        shared: true,
        kind: 'open',
      );
      await h.open();
      expect(h.access.read.rows.single.isShared, isTrue);
      expect(h.access.read.projection!.sharedTotalMinor, BigInt.from(1025));
      expect(h.box.read(publicExpenseTotalsProvider(journey)), isNull);
    },
  );
  test(
    'nonshared deposit cannot override a conflicting server closure kind',
    () async {
      final h = _Deposit(
        '{"paymentType":"common","isDeposit":true}',
        kind: 'direct',
      );
      await h.open();
      expect(h.box.read(publicExpenseTotalsProvider(journey)), isNull);
    },
  );
  testWidgets(
    'public pending string deposit is neither budget spend nor schedule principal',
    (tester) async {
      final h =
          (await tester.runAsync(
            () async => _Deposit(
              '{"paymentType":"common","isDeposit":"true","isRequest":true,"requestStatus":"pending"}',
            ),
          ))!;
      await h.open();
      final workspace = h.access.workspace;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.box,
          child: MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: Column(
                children: [
                  DashboardBudgetCard(workspace: workspace),
                  Expanded(
                    child: ScheduleListView(
                      memo: WorkspaceMemo(workspace),
                      selectedSchedules: [schedule],
                      isWishlistSelected: false,
                      selectedDate: '2026-12-20',
                      isViewer: false,
                      currentUserId: writer,
                      onDeleteSchedule: (_) async {},
                      onVoteOnWishlistPlace: (_, __) async {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(schedule.title), findsOneWidget);
      expect(
        find.text('KRW 0 / 걷은 공금: KRW 0', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('USD 10.25'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
