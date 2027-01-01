import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/public_expense_totals.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_budget_card.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_list_view.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

import '../../core/util/settlement_wire_test.dart' show id;
import '../../support/flutter_sdk.dart';
import '../expenses/expense_mutation_fixture.dart';

class _Ledger extends ExpenseFixture {
  bool mismatch = false;
  bool dollarBase = false;
  bool paged = false;
  Map<String, dynamic>? pendingMemo;
  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    Object? data;
    if (op == 'photos') data = [];
    if (op == 'schedules') {
      data = [
        {
          'id': schedule.id,
          'trip_id': journey,
          'title': schedule.title,
          'description': '',
          'sort_order': 0,
          'created_by': writer,
          'status': 'confirmed',
          'local_start_date': '2026-12-20',
        },
      ];
    }
    if (op == 'trip_expense_page') {
      final second =
          row..addAll({
            'id': id(9),
            'title': '공금 차',
            'schedule_id': schedule.id,
            'memo': '{"paymentType":"common"}',
            'currency': 'KWD',
            'total_amount': 0.001,
            'amount_base': 1,
            'fx_rate': 1000,
            'shares': [],
            'expense_participants': [],
            'settlement_kind': 'not_required',
          });
      second['ledger'].addAll({
        'expense_id': id(9),
        'original_currency': 'KWD',
        'original_amount_minor': '1',
        'base_amount_minor': '1',
        'fx_to_base': '1000',
      });
      final first = row..['schedule_id'] = schedule.id;
      if (dollarBase) {
        first.addAll({'fx_rate': 1, 'amount_base': 10.25});
        first['ledger'].addAll({
          'base_currency': 'USD',
          'fx_to_base': '1',
          'fx_kind': 'same_currency',
          'provider': null,
          'rate_date': null,
          'quoted_at': null,
          'fetched_at': null,
        });
        first['expense_participants'][0]['amount'] = 10.25;
        second.addAll({'fx_rate': 10, 'amount_base': 0.01});
        second['ledger'].addAll({'base_currency': 'USD', 'fx_to_base': '10'});
      }
      Map<String, dynamic> deposit(int n, String status) {
        final e = {
          ...second,
          'id': id(n),
          'title': '입금 $status',
          'memo': jsonEncode(
            n == 13 && pendingMemo != null
                ? pendingMemo
                : {
                  'isDeposit': true,
                  'isRequest': true,
                  'requestStatus': status,
                },
          ),
          'ledger': {...second['ledger'], 'expense_id': id(n)},
        };
        return e;
      }

      final hidden = {
        ...second,
        'id': id(15),
        'title': '비공개 원문',
        'visibility': 'private',
        'usage_type': 'private',
        'paid_by': writer,
        'created_by': writer,
        'ledger': null,
      };
      if (mismatch) second['ledger']['base_currency'] = 'EUR';
      data = {
        ...pair,
        'rows':
            deleted
                ? []
                : [
                  first,
                  second,
                  deposit(12, 'completed'),
                  deposit(13, 'pending'),
                  hidden,
                ],
        'next': null,
      };
      if (paged) {
        final next = jsonDecode(req.body)['p_after_id'] != null;
        final rows = [
          for (var n = next ? 200 : 100; n <= (next ? 200 : 199); n++)
            {
              ...second,
              'id': id(n),
              'ledger': {...second['ledger'], 'expense_id': id(n)},
            },
        ];
        data = {
          ...pair,
          'rows': rows,
          'next':
              next
                  ? null
                  : {
                    'id': rows.last['id'],
                    'expense_date': rows.last['expense_date'],
                  },
        };
      }
    }
    if (data == null) {
      final response = await super.reply(req);
      if (op == 'currency_catalog' && !catalogUnavailable) {
        data = [
          ...jsonDecode(response.body),
          {'code': 'KWD', 'exponent': 3, 'active': true},
        ];
      } else if (op == 'trips' && dollarBase) {
        data = {...jsonDecode(response.body), 'base_currency': 'USD'};
      } else if (op == 'trip_settlement_snapshot' && !deleted) {
        data = {
          ...jsonDecode(response.body),
          'public_count': 4,
          'ledger_count': 4,
          'visible_count': 5,
          'confirmed_total_minor': '1028',
          if (dollarBase) ...{'base_currency': 'USD', 'exponent': 2},
        };
        if (paged) {
          data = {
            ...data as Map,
            'public_count': 101,
            'visible_count': 101,
            'ledger_count': 101,
            'confirmed_total_minor': '101',
            'shared_total_minor': '0',
            'balances': [],
          };
        }
      } else {
        return response;
      }
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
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
    await (FontLoader('MaterialIcons')..addFont(
      File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView),
    )).load();
  });
  for (final (metadata, credit) in <(Map<String, dynamic>, int?)>[
    ({'isRequest': 'true', 'requestStatus': 'pending'}, 0),
    ({'isRequest': 'TRUE', 'requestStatus': 'sent'}, 0),
    ({'isRequest': 'True', 'requestStatus': 'completed'}, 1),
    ({'isRequest': true}, 0),
    ({'isRequest': false}, 1),
    ({'isRequest': 'FALSE'}, 1),
    ({}, 1),
    ({'isRequest': 'maybe'}, null),
    ({'isRequest': null}, null),
    ({'requestStatus': 'pending'}, null),
    ({'isRequest': true, 'requestStatus': 'unknown'}, null),
  ]) {
    test('budget metadata $metadata', () async {
      final h = _Ledger()..pendingMemo = {'isDeposit': true, ...metadata};
      await h.open();
      final totals = h.box.read(publicExpenseTotalsProvider(journey));
      // One separate confirmed deposit; never add the uncertain row to it.
      expect(totals?.deposits, credit == null ? null : BigInt.from(1 + credit));
    });
  }
  test(
    'cold, mismatched currency, catalog failure, recovery, zero and account change',
    () async {
      final h = _Ledger()..dollarBase = true;
      final totals = publicExpenseTotalsProvider(journey);
      final box = h.box;
      box.listen(totals, (_, __) {});
      await box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .ensureHome();
      expect(box.read(totals), isNull);
      expect(h.snapshots, 0);
      await h.open();
      expect(box.read(totals)!.base(box.read(totals)!.spent), 'USD 0.01');
      expect(box.read(totals)!.base(box.read(totals)!.deposits), 'USD 0.01');
      h.paged = true;
      final partial =
          await box.read(settlementProvider(journey).notifier).retry();
      expect(partial.requireValue.rows.length, 100);
      expect(partial.requireValue.projection?.reasons, isEmpty);
      expect(box.read(totals), isNull);
      await box.read(settlementProvider(journey).notifier).nextPage();
      expect(box.read(totals)!.spent, BigInt.from(101));
      h.paged = false;
      Future<void> refresh() async {
        await box
            .read(currentUserTripWorkspaceProvider(journey).notifier)
            .refreshSections(expenseSection);
      }

      h.mismatch = true;
      await refresh();
      expect(box.read(totals), isNull);
      h.mismatch = false;
      h.catalogUnavailable = true;
      await refresh();
      expect(box.read(totals), isNull);
      h.catalogUnavailable = false;
      h.dollarBase = false;
      h.deleted = true;
      await box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .ensureHome();
      await box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .refreshSections({...expenseSection, WorkspaceSection.metadata});
      expect(box.read(totals)!.spent, BigInt.zero);
      box.read(h.session.notifier).state = WorkspaceViewerIdentity(
        userId: debtor,
        generation: 2,
      );
      expect(box.read(totals), isNull);
    },
  );
  testWidgets('detail reopens a complete section after the ledger was disposed', (
    tester,
  ) async {
    final h = (await tester.runAsync(() async => _Ledger()))!..paged = true;
    await tester.runAsync(() async {
      final lease = h.box.listen(expenseAccessProvider(journey), (_, _) {});
      await h.box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .ensureHome();
      await h.box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .ensureSections(expenseSection);
      expect(h.access.read.rows.length, 101);
      lease.close();
      await h.box.pump();
    });
    expect(h.box.exists(settlementProvider(journey)), isFalse);
    expect(h.snapshots, 1);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.box,
          child: MaterialApp(
            theme: lightTheme,
            home: TripScheduleDetailScreen(
              tripId: journey,
              scheduleId: schedule.id,
            ),
          ),
        ),
      );
      // The SDK decodes large HTTP bodies on a real isolate. Observe the
      // screen-initiated request without driving the reader from the test.
      expect(h.box.exists(settlementProvider(journey)), isTrue);
      final finished = Completer<void>();
      final observer = h.box.listen(settlementProvider(journey), (_, state) {
        if (state.hasError) {
          finished.completeError(state.error!);
        } else if (state.asData?.value.complete == true) {
          finished.complete();
        }
      }, fireImmediately: true);
      try {
        await finished.future.timeout(const Duration(seconds: 5));
      } finally {
        observer.close();
      }
    });
    await tester.pumpAndSettle();
    expect(
      h.box.read(settlementProvider(journey)).asData?.value.rows.length,
      101,
      reason:
          '재진입 페이지, snapshots=${h.snapshots}, '
          'failed=${h.box.read(workspaceReadStatusProvider(journey)).failed}, '
          'state=${h.box.read(settlementProvider(journey))}, '
          '화면=${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).take(8)}',
    );
    expect(
      h.box
          .read(publicExpenseTotalsProvider(journey))
          ?.scheduleBase(schedule.id),
      'KRW 101',
    );
    expect(find.text('KRW 101', skipOffstage: false), findsOneWidget);
    expect(h.snapshots, 2);
  });
  for (final surface in ['list', 'detail', 'budget']) {
    for (final width in [320, 390, 402, 768]) {
      testWidgets('$surface exact public totals $width', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width.toDouble(), 874);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final h = (await tester.runAsync(() async => _Ledger()))!;
        late Widget child;
        if (surface == 'detail') {
          child = TripScheduleDetailScreen(
            tripId: journey,
            scheduleId: schedule.id,
          );
        } else if (surface == 'budget') {
          h.dollarBase = width == 390 || width == 768;
          final result =
              await h.box
                  .read(currentUserTripWorkspaceProvider(journey).notifier)
                  .ensureHome();
          child = Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DashboardBudgetCard(
                  workspace: result.when(
                    success: (w) => w,
                    failure: (e) => throw e,
                  ),
                ),
              ],
            ),
          );
        } else {
          await h.open();
          final workspace = h.access.workspace;
          child = ScheduleListView(
            memo: WorkspaceMemo(workspace),
            selectedSchedules: [schedule],
            isWishlistSelected: false,
            selectedDate: '2026-12-20',
            isViewer: false,
            currentUserId: writer,
            onDeleteSchedule: (_) async {},
            onVoteOnWishlistPlace: (_, __) async {},
          );
        }
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.box,
            child: RepaintBoundary(
              key: const ValueKey('totals'),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: width == 320 || width == 402 ? darkTheme : lightTheme,
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(width == 390 ? 1 : 1.3),
                      ),
                      child: child!,
                    ),
                home: Scaffold(body: child),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (surface == 'budget') {
          expect(h.snapshots, 0);
          await tester.tap(find.text('공금 예산 현황 보기'));
          await tester.pumpAndSettle();
        }
        if (surface == 'detail') {
          await tester.scrollUntilVisible(
            find.text('연동 경비 지출'),
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(find.text('공금 차'));
          await tester.pumpAndSettle();
        }
        if (surface == 'budget') {
          final amount = h.dollarBase ? 'USD 0.01' : 'KRW 1';
          expect(
            find.text('$amount / 걷은 공금: $amount', findRichText: true),
            findsOneWidget,
          );
          expect(
            find.textContaining('걷은 공금: $amount', findRichText: true),
            findsOneWidget,
          );
          expect(
            find.textContaining('KRW 1025', findRichText: true),
            findsNothing,
          );
          expect(
            find.textContaining('KRW 1,025', findRichText: true),
            findsNothing,
          );
        } else {
          expect(find.textContaining('USD 10.25'), findsOneWidget);
          expect(find.textContaining('KWD 0.001'), findsOneWidget);
          expect(find.text('비공개 원문'), findsNothing);
          if (surface == 'detail') {
            expect(find.text('KRW 1,026'), findsOneWidget);
            expect(find.textContaining('약 ₩1,025'), findsOneWidget);
          }
        }
        expect(tester.takeException(), isNull);
        expect(h.snapshots, 1);
        const dir = String.fromEnvironment('TOTALS_UI');
        if (dir.isNotEmpty) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('totals')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            await Directory(dir).create(recursive: true);
            await File(
              '$dir/$surface-$width.png',
            ).writeAsBytes(data!.buffer.asUint8List());
          });
        }
      });
    }
  }
}
