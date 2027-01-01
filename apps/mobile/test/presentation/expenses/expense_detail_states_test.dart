import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/navigation/app_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_avatar.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../../tool/profile_support/fixture.dart';
import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';

class _DetailState extends ExpenseFixture {
  _DetailState(this.kind) : super(user: debtor);
  final String kind;

  @override
  Map<String, dynamic> get row {
    final data = super.row;
    switch (kind) {
      case 'legacy':
      case 'group':
      case 'closed':
        data.addAll({
          'settlement_kind': 'batch',
          'settlement_status': kind == 'group' ? 'unsettled' : 'settled',
          'legacy_closed': kind == 'legacy',
          'batch_id':
              kind == 'legacy' ? null : '00000000-0000-0000-0000-000000000024',
          'can_confirm_direct_receipt': false,
        });
      case 'waiting':
        data['waiting'] = true;
      case 'missing':
        data['shares'][0]['amount_minor'] = null;
      case 'individual':
        data['usage_type'] = 'individual';
        data['settlement_kind'] = 'not_required';
    }
    return data;
  }
}

class _VisitedRow extends ExpenseFixture {
  _VisitedRow() : super(user: payer, warm: true);
  int pages = 0;
  @override
  Future<http.Response> reply(http.Request req) {
    if (req.url.pathSegments.last == 'trip_expense_page') pages++;
    return super.reply(req);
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
  testWidgets(
    'retained expense row never reads the next viewer or returning generation',
    (tester) async {
      final h = (await tester.runAsync(() async => _VisitedRow()))!;
      final visit = h.box.listen(settlementProvider(journey), (_, __) {});
      await tester.pump();
      final read = visit.read().requireValue;
      final workspace =
          (await h.readWorkspaceCache(
            ViewerWorkspaceKey(userId: payer, tripId: journey),
          ))!;
      final row = read.byExpenseId[mealId]!;
      final card = ExpenseItemCard(
        read: read,
        expense: row.expense,
        workspace: workspace,
        userBaseCurrency: 'KRW',
        rates: const {},
        currencyLedger: row.ledger,
        currencyLedgerLookupComplete: true,
        currencyCatalog: read.catalog.values.toList(),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.box,
          child: MaterialApp(theme: lightTheme, home: Scaffold(body: card)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('점심 식사'), findsOneWidget);
      final initial = (h.snapshots, h.pages);
      expect(initial, (1, 1));
      visit.close();
      await tester.pumpAndSettle();
      for (final (user, generation) in [(debtor, 2), (payer, 3)]) {
        h.box.read(h.session.notifier).state = WorkspaceViewerIdentity(
          userId: user,
          generation: generation,
        );
        await tester.pumpAndSettle();
        expect(
          (h.snapshots, h.pages),
          initial,
          reason: 'generation $generation',
        );
        expect(read.current, isFalse);
        tester.element(find.byType(ExpenseItemCard)).markNeedsBuild();
        await tester.pump();
        expect(find.text('점심 식사'), findsNothing);
        expect(find.text('경비 정보 확인 필요'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets('visited workspace hides its one expense across A to B to A', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 874);
    addTearDown(tester.view.reset);
    final server = (await tester.runAsync(() async => ProfileFixture()))!;
    addTearDown(server.dispose);
    final session = StateProvider(
      (_) =>
          const WorkspaceViewerIdentity(userId: profileViewer, generation: 1),
    );
    await http.runWithClient(() async {
      final box = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(session),
          ),
          currentUserProvider.overrideWith(
            (ref) => User(
              id: ref.watch(session).userId,
              appMetadata: const {},
              userMetadata: const {},
              aud: 'authenticated',
              createdAt: '2026-07-16',
            ),
          ),
          workspaceCacheStoreProvider.overrideWithValue(server.cache),
          scheduleSetupStoreProvider.overrideWith((_) async => server.cache),
        ],
      );
      addTearDown(box.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: box,
          child: MaterialApp(
            theme: lightTheme,
            home: const TripWorkspaceScreen(tripId: profileTrip),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> visit(String label) async {
        await tester.tap(
          find.descendant(
            of: find.byType(WorkspaceTabBar),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
      }

      await visit('경비');
      await tester.dragFrom(const Offset(200, 745), const Offset(0, -435));
      await tester.pumpAndSettle();
      expect(find.byType(ExpenseItemCard), findsOneWidget);
      await visit('위시리스트');
      int? count(String rpc) => server.calls['rpc/$rpc'];
      final before = (
        count('trip_settlement_snapshot'),
        count('trip_expense_page'),
      );
      expect(before, (1, 1));
      for (final (id, gen) in [
        ('00000000-0000-4000-8000-000000000004', 2),
        (profileViewer, 3),
      ]) {
        box.read(session.notifier).state = WorkspaceViewerIdentity(
          userId: id,
          generation: gen,
        );
        await tester.pumpAndSettle();
        expect(find.byType(TripDashboardTab), findsOneWidget);
        expect(find.byType(ExpenseItemCard, skipOffstage: false), findsNothing);
        expect(
          (count('trip_settlement_snapshot'), count('trip_expense_page')),
          before,
          reason: 'generation $gen',
        );
      }
      expect(server.rejected, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }, () => server);
  });
  for (final (kind, label) in [
    ('missing', '나눈 금액 확인 필요'),
    ('legacy', '기존 마감 유지 · 직접 수납 아님'),
    ('group', '묶음 정산'),
    ('closed', '묶음 마감'),
    ('waiting', '새 지출 대기'),
    ('individual', '정산 제외 지출'),
  ]) {
    testWidgets('nonpayer $kind does not acquire a receipt or edit grant', (
      tester,
    ) async {
      final h = (await tester.runAsync(() async => _DetailState(kind)))!;
      await h.open();
      final row = h.access.read.byExpenseId[mealId]!;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder:
                (context, state) => Scaffold(
                  body: ExpenseItemCard(
                    read: h.access.read,
                    access: h.access,
                    expense: row.expense,
                    workspace: h.access.workspace,
                    userBaseCurrency: 'KRW',
                    rates: const {},
                    currencyLedger: row.ledger,
                    currencyCatalog: h.access.read.catalog.values.toList(),
                    currencyLedgerLookupComplete: true,
                  ),
                ),
          ),
          GoRoute(
            path: AppRoutes.expenseDetail(journey, mealId),
            builder:
                (context, state) =>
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
      expect(
        find.text(switch (kind) {
          'missing' => '정산 확인 필요',
          'individual' => '정산 제외',
          _ => label,
        }),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.edit_note), findsNothing);
      await tester.tap(find.byType(ExpenseItemCard));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text('직접 수납 확인'), findsNothing);
      expect(find.text('수납 취소'), findsNothing);
      expect(find.text('수정'), findsNothing);
      expect(find.text('삭제'), findsNothing);
      expect(find.text('미수납으로 다시 열기'), findsNothing);
      expect(find.text('KRW 0'), findsNothing);
      expect(h.writes, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
  for (final width in [320, 390, 402, 768]) {
    for (final dark in [false, true]) {
      testWidgets('stored share and direct receipt $width dark=$dark', (
        tester,
      ) async {
        final h =
            (await tester.runAsync(() async => ExpenseFixture(user: payer)))!;
        await h.open();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(
          width.toDouble(),
          width == 402 ? 874 : 844,
        );
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.box,
            child: RepaintBoundary(
              key: const ValueKey('detail'),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: dark ? darkTheme : lightTheme,
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(
                          width == 320 || dark ? 1.35 : 1,
                        ),
                      ),
                      child: child!,
                    ),
                home: ExpenseDetailScreen(tripId: journey, expenseId: mealId),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppAvatar), findsOneWidget);
        expect(find.text('동행인'), findsOneWidget);
        expect(find.text('KRW 1,025'), findsOneWidget);
        expect(find.text('USD 10.25'), findsOneWidget);
        expect(find.text('수정'), findsNothing);
        final confirm = find.text('직접 수납 확인');
        await tester.ensureVisible(confirm);
        await tester.pumpAndSettle();
        const dir = String.fromEnvironment('DETAIL_UI');
        if (dir.isNotEmpty) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('detail')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            await Directory(dir).create(recursive: true);
            await File(
              '$dir/$width-${dark ? "dark" : "light"}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          });
        }
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.text('수납 취소'), findsOneWidget);
        expect(h.received, isTrue);
        expect(h.writes.single.$1, 'set_direct_receipt');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }
  }
}
