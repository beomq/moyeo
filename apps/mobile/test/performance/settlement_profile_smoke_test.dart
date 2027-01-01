import 'dart:convert';
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../tool/profile_support/fixture.dart';
import '../../tool/settlement_profile.dart';

void main() {
  test('nearest ranks, variable frame budgets and missing timings', () {
    FrameTiming frame(int build, int raster) => FrameTiming(
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: build,
      rasterStart: build,
      rasterFinish: build + raster,
      rasterFinishWallTime: build + raster,
    );
    final timings = [frame(9000, 4000), frame(1000, 18000)];
    final samples = List.generate(20, (i) => 20 - i);
    expect(summarizeFrames(samples, timings, 60), {
      'samples': 20,
      'frames': 2,
      'p50Us': 10,
      'p95Us': 19,
      'uiP95Us': 9000,
      'rasterP95Us': 18000,
      'overBudgetRatio': .5,
    });
    expect(summarizeFrames(samples, timings, 120)['overBudgetRatio'], 1);
    expect(() => summarizeFrames(samples, [], 60), throwsArgumentError);
    expect(() => summarizeFrames(samples, timings, 0), throwsArgumentError);
  });

  testWidgets('cold-warm-tabs: real workspace and measured content', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final fixture = (await tester.runAsync(() async => ProfileFixture()))!;
    addTearDown(fixture.dispose);
    await tester.runAsync(sl<WorldGeometryRepository>().loadCountries);
    final events = <Map<String, Object?>>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(
        SettlementProfile(
          fixture: fixture,
          warmups: 1,
          rounds: 1,
          emit: (event) {
            events.add(event);
            debugPrint('PROFILE ${jsonEncode(event)}');
          },
        ),
      );
      expect(find.byType(TripWorkspaceScreen), findsOneWidget);
      expect(events, isEmpty);
      final rendered = <int>[];
      int? expenseLoadFrame;
      for (var i = 0; i < 120 && events.length < 11; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final bar = find.byType(WorkspaceTabBar);
        if (expenseLoadFrame == i - 1) {
          expect(tester.widget<WorkspaceTabBar>(bar).selectedIndex, 2);
        }
        if (bar.evaluate().isEmpty) continue;
        final selected = tester.widget<WorkspaceTabBar>(bar).selectedIndex;
        if (rendered.lastOrNull != selected) rendered.add(selected);
        if (selected == 2) {
          final spinner = find.byType(CircularProgressIndicator);
          if (expenseLoadFrame == null) {
            // The lazy reader mounts before its first page is published.
            expenseLoadFrame = i;
            expect(spinner, findsOneWidget);
            expect(find.byType(TripExpensesTab), findsNothing);
            expect(find.text('경비 지출 내역'), findsNothing);
            expect(events.single['target'], 'home');
            continue;
          }
          expect(spinner, findsNothing);
          final tab = tester.widget<TripExpensesTab>(
            find.byType(TripExpensesTab),
          );
          expect(find.text('등록된 지출 내역이 없어요.'), findsNothing);
          expect(find.text('경비 지출 내역'), findsOneWidget);
          expect(find.text('경비 지출 내역').hitTestable(), findsOneWidget);
          expect(events, hasLength(rendered.length));
          expect(events.last['target'], 'expenses');
          final read = tab.read!;
          expect(read.current, isTrue);
          expect(read.complete, isTrue);
          expect(read.rows, hasLength(1));
          final row = read.rows.single;
          final expense = row.expense;
          expect(expense.id, '00000000-0000-4000-8000-000000000005');
          expect(expense.tripId, profileTrip);
          expect(expense.paidBy, profileViewer);
          expect(row.isShared, isTrue);
          expect(row.settlementKind, SettlementKind.open);
          expect(read.canConfirmDirectReceipt(row), isTrue);
          const members = [
            profileViewer,
            '00000000-0000-4000-8000-000000000003',
            '00000000-0000-4000-8000-000000000004',
          ];
          expect(expense.splits, {for (final id in members) id: 10000});
          expect(
            row.shares.map((s) => (s.userId, s.amountMinor, s.isSettled)),
            unorderedEquals([
              for (final id in members) (id, BigInt.from(10000), false),
            ]),
          );
          final ledger = read.ledgers.values.single;
          expect(ledger.expenseId, expense.id);
          expect(ledger.baseCurrency, 'KRW');
          expect(ledger.baseAmountMinor, BigInt.from(30000));
          expect(find.text('받을 금액: ₩20,000').hitTestable(), findsOneWidget);
          final cards = find.descendant(
            of: find.byWidget(tab),
            matching: find.byType(ExpenseItemCard),
          );
          final card = tester.widget<ExpenseItemCard>(cards);
          expect(card.read, same(read));
          expect(card.expense, same(expense));
          expect(card.currencyLedger, same(ledger));
          expect(cards.hitTestable(), findsOneWidget);
          expect(find.text('공동 식사').hitTestable(), findsOneWidget);
          expect(fixture.calls['rpc/trip_settlement_snapshot'], 1);
          expect(fixture.calls['rpc/trip_expense_page'], 1);
        }
      }
      expect(rendered, [0, 2, 1, 3, 4, 0, 2, 1, 3, 4, 0]);
      expect(events.map((e) => e['phase']), [
        'cold',
        ...List.filled(5, 'warmup'),
        ...List.filled(5, 'warm'),
      ]);
      expect(events.last['target'], 'home');
      expect(events.first['calls'], 8);
      // 마친 여행의 홈이 사진을 먼저 읽어, 사진 탭은 더 읽지 않는다.
      expect(events[1]['calls'], 15);
      expect(events.skip(5).map((e) => e['calls']), everyElement(16));
      expect(events.first['calls'], greaterThan(0));
      expect(events.first['responseBytes'], greaterThan(0));
      expect(
        events.last['calls'],
        greaterThanOrEqualTo(events.first['calls']! as int),
      );
      expect(events.last['mode'], 'debug');
      expect(fixture.calls['fx'], greaterThan(0));
      final deadline = Stopwatch()..start();
      final countries =
          fixture.calls['rpc/list_curated_destination_countries'] ?? 0;
      while (events.length < 15 &&
          deadline.elapsed < const Duration(seconds: 5)) {
        // Large PostgREST payloads are decoded on a real isolate. Let its
        // completion reach the test zone, then pump the resulting rebuild.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        final before = events.length;
        await tester.pump(const Duration(milliseconds: 16));
        if (events.length == before) continue;
        final maps = events.length - 12;
        expect(fixture.calls['rpc/discover_destinations'], 1);
        expect(
          fixture.calls['rpc/list_curated_destination_countries'],
          countries + 1 + maps,
        );
        expect(fixture.calls['rpc/get_my_visit_summary'] ?? 0, maps);
        if (maps == 0) {
          expect(find.text('일본 주요 여행지'), findsOneWidget);
          expect(find.text('도쿄').hitTestable(), findsOneWidget);
          expect(
            tester.widgetList<Text>(find.byType(Text)).map((t) => t.data),
            containsAllInOrder(['도쿄', '오사카', '교토', '요코하마']),
          );
          expect(find.text('도시 더 보기'), findsNothing);
        } else if (maps == 1) {
          expect(find.text('아직 색칠한 나라가 없어요'), findsOneWidget);
          expect(find.byType(CountryVisitMap), findsNothing);
        } else {
          final count = maps == 2 ? 1 : 1001;
          expect(find.text('1개국 · $count개 도시 · $count번의 여행'), findsOneWidget);
          final map = tester.widget<CountryVisitMap>(
            find.byType(CountryVisitMap),
          );
          expect(map.countryVisitCounts, {'JP': count});
          expect(map.cityMarkers, hasLength(count));
        }
      }
      expect(events, hasLength(15), reason: '${fixture.calls}');
      expect(events[11]['target'], 'picker');
      expect(events.skip(12).map((e) => e['visits']), [0, 1, 1001]);
      expect(
        tester.widget<CountryVisitMap>(find.byType(CountryVisitMap)).cityMarkers,
        hasLength(1001),
      );
      expect(fixture.calls['rpc/browse_curated_destinations'] ?? 0, 0);
      expect(fixture.calls['rpc/list_my_visit_destinations'] ?? 0, 0);
      expect(fixture.calls['rpc/my_visit_country_page'] ?? 0, 0);
      expect(fixture.rejected, 0);
      final attempts = fixture.attempts;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 12));
      expect(events, hasLength(15));
      expect(fixture.attempts, attempts);
    }, () => fixture);
  });

  test('cold discovery rejects missing and stale cursors', () async {
    final fixture = ProfileFixture();
    addTearDown(fixture.dispose);
    for (final stale in [false, true]) {
      await expectLater(
        fixture.post(
          Uri.parse(
            'https://profile.invalid/rest/v1/rpc/discover_destinations',
          ),
          body: jsonEncode({
            'p_country_iso2': 'JP',
            'p_query': null,
            if (stale) 'p_cursor': ['old'],
            'p_limit': 8,
          }),
        ),
        throwsStateError,
      );
    }
    expect(fixture.rejected, 2);
    expect(fixture.responseBytes, 0);
  });

  test('foreign hosts and unexpected mutations fail closed', () async {
    final fixture = ProfileFixture();
    addTearDown(fixture.dispose);
    await expectLater(
      fixture.get(Uri.parse('https://foreign.invalid/rest/v1/trips')),
      throwsStateError,
    );
    await expectLater(
      fixture.delete(Uri.parse('https://profile.invalid/rest/v1/trips')),
      throwsStateError,
    );
    expect(fixture.rejected, 2);
    expect(fixture.responseBytes, 0);
  });
}
