import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_currency_requests.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_detail_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/settlement_batch_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/expense_item_card.dart';
import 'package:moyeo/presentation/expenses/widgets/expenses_settlement_card.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

typedef _Json = Map<String, dynamic>;

// Keep Flutter's normal HTTP block for every other client.
class _Local extends http.BaseClient {
  _Local(this.origin, this.io);
  final String origin;
  final IOClient io;
  final confirmations = <_Json>[];
  bool loseNext = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.origin != origin || request.url.userInfo.isNotEmpty) {
      throw StateError('Non-fixture request');
    }
    request.followRedirects = false;
    final reply = await io.send(request);
    if (request.url.path == '/rest/v1/rpc/confirm_settlement_transfer' &&
        reply.statusCode == HttpStatus.ok) {
      confirmations.add(jsonDecode((request as http.Request).body) as _Json);
      if (loseNext) {
        loseNext = false;
        await reply.stream.drain<void>();
        throw TimeoutException('Discarded accepted receipt');
      }
    }
    return reply;
  }
}

// No platform storage or cached seed: re-entry must recover from PostgREST.
class _Cold implements WorkspaceCacheStore, WorkspaceCacheCleaner {
  @override
  Future<void> clearLegacyCaches() async {}
  @override
  Future<void> clearViewerCaches(String userId) async {}
  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {}
  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) async => null;
  @override
  Future<void> saveWorkspaceCache(ViewerWorkspaceKey key, TripWorkspace workspace,
      {required bool Function() isCurrent}) async {}
}

Future<_Journey> _connect(WidgetTester tester, IOClient io) async {
  final root = Directory.current.parent.parent.resolveSymbolicLinksSync();
  final dir = Platform.environment['MOYEO_LOCAL_SUPABASE_WORKDIR'];
  if (dir == null) throw StateError('Prepare an isolated lane 44 first');
  final check = await Process.run('bun', [
    'run', './supabase/scripts/moyeo_qa.ts', 'verify-owner',
  ], workingDirectory: root);
  expect(check.exitCode, 0);
  Future<_Json> load(String name) async =>
      jsonDecode(await File('$dir/$name.json').readAsString()) as _Json;
  final marker = await load('.moyeo-qa');
  expect(marker['repo'], root);
  expect(marker['workdir'], dir);
  expect(marker['lane'], '44');
  expect(marker['nativeRuntime'], true);
  final status = await Process.run('supabase', [
    'status', '--workdir', dir, '--output-format', 'json',
  ]);
  expect(status.exitCode, 0);
  final env = jsonDecode(status.stdout as String)['env'] as _Json;
  final url = Uri.parse((env['API_URL'] ?? env['api_url']) as String);
  expect(url.origin == 'http://127.0.0.1:${marker['apiPort']}', isTrue);
  final local = _Local(url.origin, io);
  final client = SupabaseClient(url.origin, env['ANON_KEY'] ?? env['anon_key'],
      httpClient: local, authOptions: const AuthClientOptions(autoRefreshToken: false));
  addTearDown(client.dispose);
  final cold = _Cold();
  final box = ProviderContainer(overrides: [
    authRepositoryProvider.overrideWithValue(AuthRepository(client: client)),
    tripRepositoryProvider.overrideWithValue(TripRepository(client: client)),
    settlementClientProvider.overrideWithValue(client),
    workspaceCacheStoreProvider.overrideWithValue(cold),
    workspaceCacheCleanerProvider.overrideWithValue(cold),
    tripDestinationCurrenciesLoaderProvider.overrideWithValue(
      (_) async => const Result.success([]),
    ),
  ]);
  addTearDown(box.dispose);
  final fixture = await load('qa-fixture');
  final users = fixture['users'] as _Json;
  final run = (marker['run'] as String).substring(0, 6);
  for (final role in ['owner', 'editor', 'viewer']) {
    final email = users[role]['credentials']['email'] as String;
    expect(email.startsWith('qa-$role-$run-') && email.endsWith('@example.invalid'), isTrue);
  }
  return _Journey(tester, client, local, box, users, fixture['kabul']['trip']);
}

class _Journey {
  _Journey(this.t, this.client, this.local, this.box, this.users, this.trip) {
    box.listen(expenseAccessProvider(trip), (_, next) => publications.add(next?.viewer));
  }
  final publications = <WorkspaceViewerIdentity?>[];
  final WidgetTester t;
  final SupabaseClient client;
  final _Local local;
  final ProviderContainer box;
  final _Json users;
  final String trip;
  String id(String role) => users[role]['id'] as String;
  ExpenseAccess get access => box.read(expenseAccessProvider(trip))!;
  CurrentUserTripWorkspaceViewModel get vm =>
      box.read(currentUserTripWorkspaceProvider(trip).notifier);

  Future<void> login(String role, {bool keepSheet = false}) async {
    if (!keepSheet) {
      await t.pumpWidget(UncontrolledProviderScope(
          container: box, child: const SizedBox.shrink()));
      await settle();
    }
    final prior = box.read(expenseAccessProvider(trip));
    publications.clear();
    final credentials = users[role]['credentials'];
    final email = credentials['email'] as String;
    final changed = Completer<void>();
    final sub = box.listen(currentWorkspaceViewerProvider, (_, next) {
      if (next?.userId == id(role) && !changed.isCompleted) changed.complete();
    });
    try {
      final auth = await client.auth.signInWithPassword(
        email: email, password: credentials['password'],
      );
      expect(auth.user?.id == id(role), isTrue);
      await settle();
      await changed.future.timeout(const Duration(seconds: 5));
    } finally {
      sub.close();
    }
    if (prior != null) {
      expect(prior.read.current, isFalse);
      expect(prior.read.projection, isNull);
      // A fresh workspace can already have arrived by pumpAndSettle.
      expect(publications.first, isNull);
      expect(publications.whereType<WorkspaceViewerIdentity>(),
          everyElement(box.read(currentWorkspaceViewerProvider)));
      expect(box.read(currentWorkspaceViewerProvider)!.generation,
          greaterThan(prior.viewer.generation));
    }
    expect(await vm.ensureHome(), isA<Success>());
    expect(await vm.ensureSections(expenseSection), isA<Success>());
    // The compatibility workspace may finish before the separately subscribed
    // settlement page. Join the reader; do not infer readiness from a frame.
    final page = await box.read(settlementProvider(trip).notifier).loadAll();
    expect(page.requireValue.complete, isTrue);
    expect(access.read, same(page.requireValue));
    expect(access.members[id(role)]!.role, role);
    expect(access.viewer.userId == id(role), isTrue);
    expect(access.read.current && access.read.complete, isTrue);
  }

  Future<void> settle() async {
    await t.pumpAndSettle(const Duration(milliseconds: 16),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
  }

  Future<void> tap(String label) async {
    final target = find.text(label);
    expect(target, findsOneWidget);
    await t.ensureVisible(target);
    await settle();
    await t.tap(target);
    await settle();
  }

  Future<void> board(int net, {bool cancelling = false}) async {
    final page = access.read.snapshot;
    final fresh = await stored();
    expect(fresh.complete, isTrue);
    expect(fresh.revision, page.revision);
    expect(fresh.viewerRevision, page.viewerRevision);
    expect(fresh.confirmedTotalMinor, page.confirmedTotalMinor);
    expect(fresh.balances, page.balances);
    expect(fresh.activeBatch, page.activeBatch);
    expect(fresh.pending!.expenseIds, page.pending!.expenseIds);
    expect(fresh.batchHistory.map((b) => (b.id, b.version, b.state)),
        page.batchHistory.map((b) => (b.id, b.version, b.state)));
    await t.pumpWidget(UncontrolledProviderScope(container: box,
      child: MaterialApp(theme: lightTheme,
        home: Scaffold(body: WorkspaceExpenses(workspace: access.workspace))),
    ));
    await settle();
    // Literal fixture expectations: never use the board's formatter as its oracle.
    final headline = switch (net) {
      -45000 => '보낼 금액: ₩45,000',
      -20000 => '보낼 금액: ₩20,000',
      -10000 => '보낼 금액: ₩10,000',
      -3000 => '보낼 금액: ₩3,000',
      0 => '내 남은 순액: ₩0',
      3000 => '받을 금액: ₩3,000',
      10000 => '받을 금액: ₩10,000',
      20000 => '받을 금액: ₩20,000',
      22000 => '받을 금액: ₩22,000',
      23000 => '받을 금액: ₩23,000',
      25000 => '받을 금액: ₩25,000',
      _ => throw StateError('Unexpected fixture balance: $net'),
    };
    final amount = find.descendant(of: find.byType(ExpensesSettlementCard),
        matching: cancelling ? find.textContaining('묶음 취소 동의 진행 중')
            : find.text(headline));
    expect(amount, findsOneWidget);
    if (cancelling) {
      expect(find.text('내 남은 순액: ₩0'), findsNothing);
      expect(find.textContaining('(받기)'), findsNothing);
      expect(find.textContaining('(보내기)'), findsNothing);
    }
    expect(find.byType(FloatingActionButton), access.editor ? findsOneWidget : findsNothing);
    final role = access.members[access.viewer.userId]!.role;
    expect(access.editor, role != 'viewer');
    final rows = access.read.rows;
    // Check the parents independently of the batch's active/history bucket.
    final parents = await client.from('expenses')
        .select('id,settlement_status').eq('trip_id', trip);
    final statuses = {
      for (final p in parents) p['id'] as String: p['settlement_status'] as String,
    };
    expect(statuses, {
      for (final row in rows) row.expense.id: row.expense.settlementStatus,
    });
    final settled = statuses.values.where((s) => s == 'settled').length;
    final outstanding = rows.length - settled;
    debugPrint('RT filters role=$role held=$cancelling outstanding=$outstanding settled=$settled');
    expect(find.text('정산 전 ($outstanding)'), findsOneWidget);
    expect(find.text('정산 완료 ($settled)'), findsOneWidget);
    expect(find.text('전체 (${rows.length})'), findsOneWidget);
    for (final filter in ['정산 전 (', '정산 완료 (', '전체 (']) {
      await t.tap(find.textContaining(filter));
      await settle();
      expect(amount, findsOneWidget);
      expect(find.byType(ExpenseItemCard), findsNWidgets(switch (filter) {
        '정산 전 (' => outstanding,
        '정산 완료 (' => settled,
        _ => rows.length,
      }));
      for (final row in rows) {
        final e = row.expense;
        final closed = statuses[e.id] == 'settled';
        final visible = filter == '전체 (' || (filter == '정산 완료 (') == closed;
        final card = find.byWidgetPredicate(
          (w) => w is ExpenseItemCard && w.expense.id == e.id,
        );
        expect(card, visible ? findsOneWidget : findsNothing);
        if (visible) {
          // A cached sliver child can exist below the clipped viewport.
          if (card.hitTestable().evaluate().isEmpty) {
            await t.ensureVisible(card);
            await settle();
          }
          expect(card.hitTestable(), findsOneWidget);
          expect(find.descendant(of: card, matching: find.text(e.title)), findsOneWidget);
          expect(find.descendant(of: card, matching: find.text(
              'KRW ${row.ledger!.originalAmountMinor}')), findsOneWidget);
          if (row.batchId != null) {
            expect(find.descendant(of: card, matching: find.text(
                closed ? '묶음 마감' : '묶음 정산')), findsOneWidget);
          } else if (row.waiting) {
            expect(find.descendant(of: card, matching: find.text('새 지출 대기')),
                findsOneWidget);
          }
        }
      }
      // The header sliver may have left the viewport after the last card.
      final position = t.state<ScrollableState>(find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ).first).position;
      position.jumpTo(position.minScrollExtent);
      await settle();
      expect(find.text('경비 지출 내역'), findsOneWidget);
      expect(amount, findsOneWidget);
      if (access.read.rows.length == 1) {
        final closed = access.read.rows.single.expense.settlementStatus == 'settled';
        final visible = filter == '전체 (' || (filter == '정산 완료 (') == closed;
        expect(find.descendant(of: find.byType(ExpenseItemCard),
            matching: find.text('KRW 30000')), visible ? findsOneWidget : findsNothing);
      }
    }
    debugPrint('RT board role=$role page=${page.visibleCount} net=$net '
        'cancelling=$cancelling fresh=true filters=3');
  }

  Future<void> direct(Set<String> received) async {
    final read = access.read;
    final s = read.snapshot;
    final net = 20000 - 10000 * received.length;
    expect(s.confirmedTotalMinor, BigInt.from(30000));
    expect(s.sharedTotalMinor, BigInt.from(30000));
    expect(s.balances, hasLength(3));
    final expected = {id('owner'): net, for (final role in ['editor', 'viewer'])
      id(role): received.contains(role) ? 0 : -10000};
    for (final b in s.balances) {
      expect(b.owedMinor, BigInt.from(10000));
      expect(b.paidMinor, BigInt.from(b.userId == id('owner') ? 30000 : 0));
      expect(b.netMinor, BigInt.from(expected[b.userId]!));
      expect(read.projection!.balances[b.userId], b);
    }
    final row = read.rows.single;
    expect(row.ledger!.originalAmountMinor, BigInt.from(30000));
    expect(row.shares.map((x) => x.amountMinor), everyElement(BigInt.from(10000)));
    expect(row.shares, hasLength(3));
    expect(row.expense.settlementStatus == 'settled', received.length == 2);
    for (final role in ['editor', 'viewer']) {
      final share = row.shares.singleWhere((v) => v.userId == id(role));
      expect(share.isSettled, received.contains(role));
      expect(share.settledAt != null, received.contains(role));
    }
    await board(expected[access.viewer.userId]!);
    debugPrint('RT direct net=$net gross=30000 filters=3');
    expect(read.projection!.balances[id('owner')]!.netMinor, BigInt.from(net));
  }

  Future<void> reenter(Set<String> received) async {
    for (final role in ['viewer', 'editor', 'owner']) {
      await login(role);
      await direct(received);
    }
  }

  Future<void> toggle(String role, bool received) async {
    final key = ExpenseDetailKey(tripId: trip, expenseId: access.read.rows.single.expense.id);
    final provider = expenseDetailViewModelProvider(key);
    final sub = box.listen(provider, (_, _) {});
    try {
      expect(await box.read(provider.notifier).toggleSettlement(access, id(role), received),
          ExpenseSave.confirmed);
    } finally {
      sub.close();
    }
  }

  Future<String> add(String payer, Map<String, int> shares) async {
    final total = BigInt.from(shares.values.reduce((a, b) => a + b));
    final result = await CurrencyRepository(client: client).createExpenseV2(
      ExpenseV2Create(tripId: trip, title: '공동 지출 $total',
        originalAmountMinor: total, originalCurrency: 'KRW',
        baseAmountMinor: total, fx: FxSnapshot.sameCurrency(),
        paidBy: id(payer), expenseDate: access.read.rows.first.expense.expenseDate,
        usageType: ExpenseUsageType.shared, participantIds: shares.keys.map(id).toList(),
        participantAmountsMinor: shares.values.map(BigInt.from).toList(),
        idempotencyKey: const Uuid().v4()),
    );
    expect(result, isA<Success>());
    expect(await vm.refreshSections(expenseSection, afterWrite: true), isA<Success>());
    return (result as Success<String, Exception>).value;
  }

  Future<void> sheet() async {
    await tap('묶음 정산 · 수령 내역');
    expect(find.byType(BottomSheet), findsOneWidget);
    final s = access.read.snapshot;
    if (s.batch == null && s.pending!.expenseCount > 0) {
      final p = await box.read(batchPreviewProvider(trip).future);
      expect(p!.canOpen, access.members[access.viewer.userId]!.role == 'owner');
      await settle();
    }
    expect(find.text('경비와 동행인 정보를 모두 불러와야 해요.'), findsNothing);
    expect(find.text('정산 내역 다시 불러오기'), findsNothing);
  }

  Future<void> record(String action, String status) async {
    await tap(action);
    await tap('확인하고 기록');
    final state = box.read(settlementBatchProvider(trip));
    expect(state.busy, isFalse);
    expect(state.error, isNull);
    if (access.read.snapshot.batch == null) {
      await box.read(batchPreviewProvider(trip).future);
      await settle();
    }
    expect(find.text(status), findsOneWidget);
    await tap('닫기');
  }

  // Contrast the previously closed sources with a cancellation that never
  // reached close. All three parents must stay open but locked until reversal.
  Future<void> cancelPartial() async {
    final previous = access.read.snapshot.batchHistory.single;
    final ids = {...sourceIds, waitingId};
    for (final (action, state, version, net) in [
      ('묶음 정산 시작', 'open', 1, 23000),
      ('돈을 받았어요', 'partial', 2, 0),
      ('묶음 취소 요청', 'cancelling', 3, 0),
      ('돈을 돌려줬어요', 'cancelled', 4, 23000),
    ]) {
      await sheet();
      await tap(action);
      await tap('확인하고 기록');
      final result = box.read(settlementBatchProvider(trip));
      expect(result.busy, isFalse);
      expect(result.error, isNull);
      final s = access.read.snapshot;
      final released = state == 'cancelled';
      expect(s.batch == null, released);
      expect(s.batchHistory, hasLength(released ? 2 : 1));
      final batch = s.batch ?? s.batchHistory.singleWhere((b) => b.id != previous.id);
      expect(batch.id, isNot(previous.id));
      expect(batch.version, version);
      expect(batch.state, state);
      expect(batch.closedAt, isNull);
      expect(batch.expenseIds, unorderedEquals(ids));
      expect(batch.transfers.map((t) => t.received), [version >= 2, false]);
      expect(batch.transfers.map((t) => t.reversed), [released, false]);
      expect(batch.remainingTransfers, hasLength(version >= 3 ? 0 : 3 - version));
      expect(s.confirmedTotalMinor, BigInt.from(78000));
      expect(s.pending!.totalMinor, BigInt.from(released ? 58000 : 0));
      for (final key in ids) {
        final row = access.read.byExpenseId[key]!;
        expect(row.expense.settlementStatus, 'unsplit');
        expect(row.batchId, released ? isNull : batch.id);
        expect(row.shares.where((x) => x.isSettled), isEmpty);
      }
      // The old cancelled history can put the close button off screen.
      await t.tapAt(const Offset(20, 20));
      await settle();
      expect(find.byType(BottomSheet), findsNothing);
      await board(net, cancelling: state == 'cancelling');
      expect(find.text('정산 전 (3)'), findsOneWidget);
      expect(find.text('정산 완료 (0)'), findsOneWidget);
      debugPrint('RT partial-control state=$state released=$released settled=0');
    }
  }

  // Compare every party, not just the current payee. The last 3,000 must
  // not be netted against a frozen instruction or closed with its parents.
  Future<void> stage(int version, {bool extra = true}) async {
    final read = access.read;
    final s = read.snapshot;
    final gross = extra ? 78000 : 75000;
    expect(s.confirmedTotalMinor, BigInt.from(gross));
    expect(s.sharedTotalMinor, BigInt.from(gross));
    expect(read.rows, hasLength(extra ? 3 : 2));
    final (owner, viewer) = switch (version) {
      0 || 1 => (20000, 25000),
      2 => (20000, 0),
      3 => (3000, -3000),
      4 || 5 => (0, 0),
      6 => (23000, 22000),
      _ => throw StateError('Unexpected version'),
    };
    final accounts = {
      id('owner'): (extra ? 33000 : 30000, 10000, owner),
      id('viewer'): (45000, extra ? 23000 : 20000, viewer),
      id('editor'): (0, 45000, -owner - viewer),
    };
    expect(s.balances, hasLength(3));
    for (final b in s.balances) {
      final (paid, owed, net) = accounts[b.userId]!;
      expect(b.paidMinor, BigInt.from(paid));
      expect(b.owedMinor, BigInt.from(owed));
      expect(b.netMinor, BigInt.from(net));
      expect(read.projection!.balances[b.userId], b);
    }
    final history = version == 3 || version == 6;
    expect(s.batchHistory, hasLength(history ? 1 : 0));
    expect(s.batch == null, version == 0 || history);
    final pending = s.pending!;
    expect(pending.totalMinor, BigInt.from(version == 0 ? 55000 :
        version == 6 ? 58000 : extra ? 3000 : 0));
    expect(pending.expenseCount, version == 0 ? 2 : version == 6 ? 3 : extra ? 1 : 0);
    if (version > 0) {
      final batch = s.batch ?? s.batchHistory.single;
      expect(batch.version, version);
      expect(batch.state, const ['', 'open', 'partial', 'closed',
        'cancelling', 'cancelling', 'cancelled'][version]);
      expect(batch.transfers.map((x) => (x.fromUserId, x.toUserId, x.amountMinor)), [
        (id('editor'), id('viewer'), BigInt.from(25000)),
        (id('editor'), id('owner'), BigInt.from(20000)),
      ]);
      expect(batch.remainingTransfers.map((x) => x.amountMinor), [
        if (version == 1) BigInt.from(25000),
        if (version <= 2) BigInt.from(20000),
      ]);
      expect(batch.transfers.map((x) => x.received), [version >= 2, version >= 3]);
      expect(batch.transfers.map((x) => x.reversed), [version >= 5, version == 6]);
      expect(batch.expenseIds, unorderedEquals(sourceIds));
      if (version == 3) {
        frozenClose ??= batch.closedAt!;
      }
      expect(batch.closedAt, frozenClose);
      for (final key in sourceIds) {
        final row = read.byExpenseId[key]!;
        expect(row.batchId, version == 6 ? isNull : batch.id);
        expect(row.expense.settlementStatus == 'settled', version >= 3 && version < 6);
        expect(row.shares.where((x) => x.isSettled), isEmpty);
      }
      if (extra) {
        expect(pending.expenseIds, contains(waitingId));
        expect(read.byExpenseId[waitingId]!.waiting, !history);
      }
    }
    await board(accounts[access.viewer.userId]!.$3, cancelling: version == 4 || version == 5);
    final closed = frozenClose != null && version != 6 ? sourceIds.length : 0;
    expect(find.text('정산 완료 ($closed)'), findsOneWidget);
    expect(find.text('정산 전 (${read.rows.length - closed})'), findsOneWidget);
    if (history) expect(find.text('묶음 이력 1건'), findsOneWidget);
    debugPrint('RT v=$version gross=$gross owner=$owner viewer=$viewer pending=${pending.totalMinor}');
  }

  final sourceIds = <String>[];
  DateTime? frozenClose;
  late final String waitingId;

  Future<SettlementSnapshot> stored() async => SettlementSnapshot.fromJson(
      await client.rpc('trip_settlement_snapshot', params: {'p_trip_id': trip}) as _Json);

  Future<void> denied(String rpc, _Json args, String reason) async {
    final before = await stored();
    await expectLater(client.rpc(rpc, params: {...args, 'p_request_id': const Uuid().v4()}),
        throwsA(isA<PostgrestException>().having((e) => e.message, 'reason', reason)));
    final after = await stored();
    expect(after.revision, before.revision);
    expect(after.balances, before.balances);
    expect(after.activeBatch, before.activeBatch);
  }

  Future<void> lostReceipt() async {
    final shown = access.read.snapshot.batch!;
    local.loseNext = true;
    await tap('돈을 받았어요');
    await tap('확인하고 기록');
    expect(local.confirmations, hasLength(1));
    expect(local.loseNext, isFalse);
    expect(box.read(settlementBatchProvider(trip)).error, ExpenseWriteError.unknown);
    expect(find.text(ExpenseWriteError.unknown.message), findsOneWidget);
    expect(find.text('진행 중 · 일부는 받았다고 기록했어요'), findsNothing);
    expect(find.textContaining('받았다고 기록했어요'), findsNothing);
    expect(access.read.snapshot.batch, same(shown));
    final committed = await stored();
    expect(committed.batch!.version, 2);
    expect(committed.batch!.transfers.first.received, isTrue);
    expect(committed.batch!.remainingTransfers.single.amountMinor, BigInt.from(20000));
    final first = local.confirmations.single;
    expect(validExpenseId(first['p_request_id']), isTrue);
    expect(first['p_transfer_id'], shown.transfers.first.id);
    await record('돈을 받았어요', '진행 중 · 일부는 받았다고 기록했어요');
    expect(local.confirmations, hasLength(2));
    expect(local.confirmations.last, first);
    expect(access.read.snapshot.revision, committed.revision);
    expect(access.read.snapshot.activeBatch, committed.activeBatch);
    debugPrint('RT dropped=200 unknown=true replayIdentical=true version=2');
  }

  Future<void> batches() async {
    await login('editor');
    sourceIds.add(access.read.rows.single.expense.id);
    sourceIds.add(await add('viewer', {'viewer': 10000, 'editor': 35000}));
    await stage(0, extra: false);
    await sheet();
    expect(find.text('묶음 정산 시작'), findsNothing);
    await denied('open_settlement_batch', {
      'p_trip_id': trip, 'p_expected_revision': '${access.read.snapshot.revision}',
      'p_confirm_zero_net': false,
    }, 'trip_owner_required');
    await tap('닫기');

    await login('owner');
    await stage(0, extra: false);
    await sheet();
    await tap('묶음 정산 시작');
    await tap('돌아가기');
    expect(access.read.snapshot.batch, isNull);
    await record('묶음 정산 시작', '진행 중 · 아직 받은 기록이 없어요');
    await stage(1, extra: false);

    final open = access.read.snapshot.batch!;
    await denied('confirm_settlement_transfer', {
      'p_transfer_id': open.transfers.first.id, 'p_expected_batch_version': '1',
    }, 'transfer_denied');
    await sheet();
    await tap('돈을 받았어요');
    expect(find.text('확인하고 기록'), findsOneWidget);
    await login('viewer', keepSheet: true);
    expect(find.text('현재 계정으로 다시 열어 주세요.'), findsOneWidget);
    expect(find.text('확인하고 기록'), findsNothing);
    expect(find.text('묶음 취소 요청'), findsNothing);
    expect(local.confirmations, isEmpty);
    await tap('닫기');
    await stage(1, extra: false);
    await sheet();
    expect(find.text('묶음 취소 요청'), findsNothing);
    final editorFirst = id('editor').compareTo(id('viewer')) < 0;
    final from = editorFirst ? 1 : 2;
    expect(find.textContaining('동명이인 ($from) → 동명이인 (${3 - from}) · 25,000원'),
        findsOneWidget);
    await denied('request_batch_cancel', {
      'p_batch_id': open.id, 'p_expected_batch_version': '1',
    }, 'trip_owner_required');
    await lostReceipt();
    await stage(2, extra: false);

    await login('editor');
    await stage(2, extra: false);
    waitingId = await add('owner', {'viewer': 3000});
    await stage(2);
    await sheet();
    expect(find.text('아직 정산하지 않은 경비 1건 · 각자 나눠 낼 돈의 합 3,000원'), findsOneWidget);
    expect(find.text('돈을 받았어요'), findsNothing);
    expect(find.text('묶음 취소 요청'), findsNothing);
    await tap('닫기');

    await login('owner');
    await stage(2);
    expect(access.canConfirmDirectReceipt(access.read.byExpenseId[waitingId]!,
        id('viewer'), true), isFalse);
    await denied('set_direct_receipt', {
      'p_expense_id': waitingId, 'p_user_id': id('viewer'), 'p_received': true,
      'p_expected_revision': '${access.read.snapshot.revision}',
    }, 'expense_locked');
    await sheet();
    await record('돈을 받았어요', '지난 정산 · 정산 완료');
    await stage(3);
    await login('viewer');
    await stage(3);
    await sheet();
    expect(find.text('묶음 취소 요청'), findsNothing);
    expect(find.text('돈을 받았어요'), findsNothing);
    await tap('닫기');

    await login('owner');
    await stage(3);
    await sheet();
    await record('묶음 취소 요청', '진행 중 · 취소 동의를 기다려요');
    await stage(4);
    await denied('ack_batch_reversal', {
      'p_transfer_id': open.transfers.first.id, 'p_expected_batch_version': '4',
      'p_reason': 'returned',
    }, 'transfer_denied');
    await login('viewer');
    await stage(4);
    await denied('ack_batch_reversal', {
      'p_transfer_id': open.transfers.first.id, 'p_expected_batch_version': '4',
      'p_reason': 'invalid',
    }, 'invalid_reversal');
    await sheet();
    await record('돈을 돌려줬어요', '진행 중 · 취소 동의를 기다려요');
    await stage(5);
    await login('owner');
    await stage(5);
    await sheet();
    await record('받았다고 잘못 기록했어요', '지난 정산 · 취소 완료');
    await stage(6);
    for (final role in ['viewer', 'editor', 'owner']) {
      await login(role);
      await stage(6);
    }
  }
}

void main() {
  final io = IOClient(HttpClient()..findProxy = (_) => 'DIRECT');
  final binding = LiveTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets('three-actors: local settlement roundtrip', (t) async {
    addTearDown(io.close);
    await binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => binding.setSurfaceSize(null));
    final j = await _connect(t, io);
    await j.reenter({});
    await j.toggle('editor', true);
    await j.direct({'editor'});
    await j.reenter({'editor'});
    await j.toggle('viewer', true);
    await j.direct({'editor', 'viewer'});
    await j.reenter({'editor', 'viewer'});
    await j.toggle('viewer', false);
    await j.direct({'editor'});
    await j.reenter({'editor'});
    await j.toggle('editor', false);
    await j.direct({});
    await j.reenter({});
    await j.batches();
    await j.cancelPartial();
  }, timeout: const Timeout(Duration(seconds: 100)));
}
