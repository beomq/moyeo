import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_list_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../tool/profile_support/fixture.dart';
import '../core/util/settlement_wire_test.dart' show id;
import '../presentation/shopping/purchase_fixture.dart' show capture, frame, loadFonts;

// Keep the profile fixture's real repositories, three members and request
// checks. Give the other meals distinct row IDs and triple both rollups.
class _Trip extends ProfileFixture {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await super.send(request);
    final key = request.url.pathSegments.last;
    if (!const {
      'shopping_items', 'currency_catalog', 'trip_settlement_snapshot', 'trip_expense_page',
    }.contains(key)) {
      return response;
    }
    final dynamic data = jsonDecode(await response.stream.bytesToString());
    switch (key) {
      case 'shopping_items':
        data.first.addAll({'id': id(500), 'currency': 'USD', 'target_price': '10.25', 'category': 'gift'});
      case 'currency_catalog':
        data.add({'code': 'USD', 'exponent': 2, 'active': true});
      case 'trip_settlement_snapshot':
        data['public_count'] = data['visible_count'] = data['ledger_count'] = 3;
        data['confirmed_total_minor'] = data['shared_total_minor'] = '90000';
        final pending = data['pending'];
        pending['expense_ids'].addAll([id(6), id(7)]);
        pending['expense_count'] = 3;
        pending['share_count'] = 6;
        pending['outstanding_minor'] = '60000';
        for (final summary in [data, pending]) {
          for (final row in summary['balances']) {
            for (final field in ['paid_minor', 'owed_minor', 'net_minor']) {
              row[field] = '${int.parse(row[field]) * 3}';
            }
          }
        }
      case 'trip_expense_page':
        final first = jsonEncode(data['rows'].single);
        for (final (n, title) in [(6, '공동 교통'), (7, '공동 간식')]) {
          final other = jsonDecode(first);
          other['id'] = other['ledger']['expense_id'] = id(n);
          other['title'] = title;
          for (final (i, share) in (other['expense_participants'] as List).indexed) {
            share['id'] = id(n * 10 + i);
            share['expense_id'] = id(n);
          }
          data['rows'].add(other);
        }
    }
    final bytes = utf8.encode(jsonEncode(data));
    return http.StreamedResponse(Stream.value(bytes), response.statusCode,
        request: request, headers: response.headers, contentLength: bytes.length);
  }
}

void main() {
  setUpAll(loadFonts);
  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    testWidgets('purchase keyboard preserves collapsed expenses $theme', (tester) async {
      const size = Size(402, 874);
      const safe = FakeViewPadding(top: 62, bottom: 34);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size
        ..viewPadding = safe
        ..padding = safe;
      addTearDown(tester.view.reset);
      final server = (await tester.runAsync(() async => _Trip()))!;
      addTearDown(server.dispose);
      await http.runWithClient(() async {
        final container = ProviderContainer(overrides: [
          currentUserProvider.overrideWith((_) => const User(
            id: profileViewer, appMetadata: {}, userMetadata: {},
            aud: 'authenticated', createdAt: '2026-07-16',
          )),
          currentWorkspaceViewerProvider.overrideWith((_) =>
              const WorkspaceViewerIdentity(userId: profileViewer, generation: 1)),
          workspaceCacheStoreProvider.overrideWithValue(server.cache),
          scheduleSetupStoreProvider.overrideWith((_) async => server.cache),
        ]);
        addTearDown(container.dispose);
        await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(key: frame, child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: (dark ? darkTheme : lightTheme).copyWith(platform: TargetPlatform.iOS),
            home: const TripWorkspaceScreen(tripId: profileTrip),
          )),
        ));
        await tester.pumpAndSettle();
        final tabs = find.byType(WorkspaceTabBar);
        Future<void> visit(String label) async {
          await tester.tap(find.descendant(of: tabs, matching: find.text(label)));
          await tester.pumpAndSettle();
        }

        await visit('경비');
        final nested = tester.state<NestedScrollViewState>(find.byType(NestedScrollView));
        final outer = nested.outerController.position;
        await tester.dragFrom(const Offset(201, 743), const Offset(0, -434));
        await tester.pumpAndSettle();
        final expenses = nested.innerController.positions.single;
        final start = expenses.pixels;
        final header = tester.getRect(tabs);
        final filter = find.text('전체 (3)');
        final first = find.byType(ExpenseItemCard).first;
        final controls = [filter, first, find.text('정산 전 (3)')];
        final initial = controls.map(tester.getRect).toList();
        debugPrint('$theme initial=$start max=${expenses.maxScrollExtent} header=$header $initial');
        expect(outer.pixels, outer.maxScrollExtent);
        expect(outer.pixels, greaterThan(0));
        expect(start, greaterThan(0));
        expect(start, expenses.maxScrollExtent);
        expect(find.byType(ExpenseItemCard), findsNWidgets(3));
        await capture(tester, '$theme-before');
        await visit('위시리스트');
        await tester.tap(find.text('선물'));
        await tester.pumpAndSettle();
        final shopping = nested.innerController.positions.single;
        final calls = Map.of(server.calls);
        final filters = expensesListViewModelProvider(profileTrip);

        for (final keyboard in [false, true]) {
          final phase = keyboard ? 'keyboard' : 'ordinary';
          final offsets = <double>[];
          expect(nested.innerController.positions.single, same(shopping));
          expect(tester.widget<Text>(find.text('선물')).style!.fontWeight, FontWeight.bold);
          await tester.tap(find.text('구매하기'));
          await tester.pumpAndSettle();
          final modal = find.byType(ShoppingPurchaseDialog);
          expect(modal, findsOneWidget);
          expect(find.text('10.25'), findsOneWidget);
          Future<void> inset(double height) async {
            tester.view
              ..viewInsets = FakeViewPadding(bottom: height)
              ..padding = FakeViewPadding(top: safe.top, bottom: (safe.bottom - height).clamp(0, safe.bottom));
            await tester.pump(const Duration(milliseconds: 16));
            offsets.add(expenses.pixels);
            debugPrint('$theme inset=$height pixels=${expenses.pixels} '
                'max=${expenses.maxScrollExtent} viewport=${expenses.viewportDimension}');
          }

          const raised = 302.0;
          if (keyboard) {
            final rate = find.widgetWithText(TextField, '실제 환율 (1 USD → KRW)');
            await tester.tap(rate);
            await tester.pump();
            expect(tester.widget<TextField>(rate).controller!.text, isEmpty);
            expect(tester.testTextInput.isVisible, isTrue);
            for (final h in [16.0, 32.0, 96.0, raised]) {
              await inset(h);
            }
            await tester.pumpAndSettle();
            expect(MediaQuery.viewInsetsOf(tester.element(modal)).bottom, raised);
            for (final action in [find.byType(OutlinedButton), find.byType(ElevatedButton)]) {
              final button = find.descendant(of: modal, matching: action);
              expect(button.hitTestable(), findsOneWidget);
              expect(tester.getRect(button).bottom, lessThanOrEqualTo(size.height - raised));
            }
            await capture(tester, '$theme-raised');
          }
          await tester.tap(find.text('취소'));
          if (keyboard) {
            for (final h in [180.0, 32.0, 16.0, 0.0]) {
              await inset(h);
            }
          }
          await tester.pumpAndSettle();
          expect(modal, findsNothing);
          expect(find.text('살 것 (1)').hitTestable(), findsOneWidget);
          await visit('경비');
          await capture(tester, '$theme-$phase');
          final current = controls.map(tester.getRect).toList();
          debugPrint('$theme $phase returned=${expenses.pixels} $current calls=${server.calls}');
          expect(server.rejected, 0);
          expect(server.calls, calls);
          expect(nested.innerController.positions.single, same(expenses));
          expect(tester.widget<WorkspaceTabBar>(tabs).selectedIndex, 2);
          expect(container.read(filters).filter, ExpensesListFilter.all);
          expect(outer.pixels, outer.maxScrollExtent);
          expect(tester.getRect(tabs), header);
          expect(expenses.pixels, start);
          expect(offsets, everyElement(start));
          expect(current, initial);
          for (final control in controls) {
            expect(control.hitTestable(), findsOneWidget);
          }
          await visit('위시리스트');
          expect(nested.innerController.positions.single, same(shopping));
          expect(tester.widget<Text>(find.text('선물')).style!.fontWeight, FontWeight.bold);
          expect(server.calls, calls);
        }
      }, () => server);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
}
