import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/widgets/expenses_settlement_card.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_batch_sheet.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';
import 'package:moyeo/presentation/expenses/viewmodels/settlement_batch_viewmodel.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import 'expense_mutation_fixture.dart';
import 'settlement_batch_fixture.dart';
import '../../support/flutter_sdk.dart';
import '../../core/util/settlement_wire_test.dart' show Json, id;

enum _Proof { valid, wrongSource, wrongTransfer, missingSource }

class _UnconfirmedFixture extends BatchFixture {
  _UnconfirmedFixture() : super(user: payer, stage: 'cancelling');
  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    if (op == 'ack_batch_reversal' && writes.isEmpty) {
      writes.add((op, jsonDecode(req.body) as Json));
      return http.Response(
        '{}',
        200,
        request: req,
        headers: {'content-type': 'application/json'},
      );
    }
    return super.reply(req);
  }
}

class _NamesFixture extends BatchFixture {
  _NamesFixture() : super(user: payer, stage: 'open');

  @override
  Future<http.Response> reply(http.Request req) async {
    if (req.url.pathSegments.last != 'list_trip_member_displays') {
      return super.reply(req);
    }
    return http.Response.bytes(
      utf8.encode(
        jsonEncode([
          {'id': debtor, 'name': ' 동행인 '},
          {'id': writer, 'name': '  '},
          {'id': payer, 'name': '동행인'},
        ]),
      ),
      200,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

class _ProofFixture extends BatchFixture {
  _ProofFixture() : super(user: payer, stage: 'open');
  var proof = _Proof.valid;

  @override
  Json get batch {
    final value = super.batch;
    if (proof == _Proof.wrongSource) value['expense_ids'] = [id(999)];
    if (proof == _Proof.missingSource) value.remove('expense_ids');
    return value;
  }

  @override
  Json get transfer {
    final value = super.transfer;
    if (proof == _Proof.wrongTransfer) value['amount_minor'] = '1';
    return value;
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
  testWidgets('signed-out sheet does not touch a client or show any money', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentWorkspaceViewerProvider.overrideWithValue(null)],
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showSettlementBatchSheet(context, tripId: journey),
                  child: const Text('묶음 열기'),
                ),
          ),
        ),
      ),
    );
    await tap(tester, '묶음 열기');
    expect(find.text('현재 계정으로 다시 열어 주세요.'), findsOneWidget);
    expect(find.textContaining('KRW'), findsNothing);
    expect(find.text('내 수령 확인'), findsNothing);
  });
  testWidgets('visible member labels agree on the board, route and receipt', (
    tester,
  ) async {
    final h = (await tester.runAsync(() async => _NamesFixture()))!;
    await h.open();
    final labels = SettlementMemberLabels.of(h.access.workspace);
    expect(labels.label(writer), '이름 없는 동행인');
    expect(labels.label(id(99)), '이전 동행인');
    expect(labels.label(null), '이전 동행인');
    final reordered = SettlementMemberLabels.of(
      h.access.workspace.copyWith(
        members: h.access.workspace.members.reversed.toList(),
      ),
    );
    expect(reordered.label(payer), labels.label(payer));
    expect(reordered.label(debtor), labels.label(debtor));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.box,
        child: RepaintBoundary(
          key: const ValueKey('batch-capture'),
          child: MaterialApp(
            theme: lightTheme,
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: WorkspaceExpenses(workspace: h.access.workspace),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('동행인 (1)님의 정산 현황'), findsOneWidget);
    expect(find.text('From. 동행인 (2) (받기)'), findsOneWidget);
    await capture(tester, 'normalized-board');
    await tap(tester, '묶음 정산 · 수령 내역');
    const route = '동행인 (2) → 동행인 (1) · KRW 1025';
    expect(find.textContaining(route), findsOneWidget);
    await tap(tester, '내 수령 확인');
    expect(find.textContaining(route), findsOneWidget);
    await capture(tester, 'normalized-confirmation');
    expect(find.textContaining(payer), findsNothing);
    expect(find.textContaining(debtor), findsNothing);
    expect(h.writes, isEmpty);
    await tap(tester, '확인하고 기록');
    expect(h.writes.single.$2['p_transfer_id'], id(74));
  });
  testWidgets(
    'receiver-only: viewer can open grouped receipt history without writing',
    (tester) async {
      final h =
          (await tester.runAsync(() async {
            final fixture = BatchFixture(user: payer, stage: 'open');
            await fixture.open();
            return fixture;
          }))!;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.box,
          child: RepaintBoundary(
            key: const ValueKey('batch-capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: lightTheme,
              home: Scaffold(
                body: TripExpensesTab(
                  workspace: h.access.workspace,
                  read: h.access.read,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final entry = find.descendant(
        of: find.byType(ExpensesSettlementCard),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(entry, findsOneWidget);
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await capture(tester, 'board-entry');
      expect(h.writes, isEmpty);
    },
  );

  for (final size in [320, 390, 402, 768]) {
    testWidgets('receiver-only: $size receipt refresh and re-entry', (
      tester,
    ) async {
      final h =
          (await tester.runAsync(() async {
            final fixture = BatchFixture(user: payer, stage: 'open');
            await fixture.open();
            return fixture;
          }))!;
      await mount(tester, h, size, dark: size == 390 || size == 768);
      expect(h.previews, 0);
      await tap(tester, '묶음 열기');
      expect(find.text('내 수령 확인'), findsOneWidget);
      expect(find.text('묶음 취소 요청'), findsNothing);
      await capture(tester, 'receipt-$size');
      await tap(tester, '내 수령 확인');
      expect(h.writes, isEmpty);
      await tap(tester, '확인하고 기록');
      expect(h.writes.single.$1, 'confirm_settlement_transfer');
      expect(find.text('내 수령 확인'), findsNothing);
      expect(find.text('이력 · 마감 완료'), findsOneWidget);
      if (size == 402) await capture(tester, 'closed-402');
      await tap(tester, '닫기');
      await tap(tester, '묶음 열기');
      expect(find.text('내 수령 확인'), findsNothing);
      expect(h.previews, 0);
      expect(h.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'owner previews, open needs consent, stale reload never replays',
    (tester) async {
      final h =
          (await tester.runAsync(() async {
            final fixture = BatchFixture();
            await fixture.open();
            return fixture;
          }))!;
      await mount(tester, h, 390);
      expect(h.previews, 0);
      await tap(tester, '묶음 열기');
      expect(h.previews, 1);
      await tap(tester, '묶음 정산 시작');
      await tap(tester, '돌아가기');
      expect(h.writes, isEmpty);
      h.stale = true;
      await tap(tester, '묶음 정산 시작');
      await tap(tester, '확인하고 기록');
      expect(find.text(ExpenseWriteError.stale.message), findsOneWidget);
      expect(h.writes, hasLength(1));
      h.stale = false;
      await tap(tester, '묶음 정산 시작');
      await tap(tester, '확인하고 기록');
      expect(h.writes.last.$2['p_confirm_zero_net'], false);
      expect(
        h.writes.first.$2['p_request_id'],
        isNot(h.writes.last.$2['p_request_id']),
      );
      expect(find.text('진행 중 · 수령 대기'), findsOneWidget);
      expect(find.text('내 수령 확인'), findsNothing);
    },
  );

  testWidgets('offsetting shares require explicit zero-net consent', (
    tester,
  ) async {
    final h =
        (await tester.runAsync(() async {
          final fixture = BatchFixture(offset: true);
          await fixture.open();
          return fixture;
        }))!;
    await mount(tester, h, 320);
    await tap(tester, '묶음 열기');
    await tap(tester, '이체 없이 마감');
    await capture(tester, 'zero-consent');
    expect(h.writes, isEmpty);
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    await capture(tester, 'zero-consent-actions');
    await tap(tester, '돌아가기');
    expect(h.writes, isEmpty);
    await tap(tester, '이체 없이 마감');
    await tap(tester, '확인하고 기록');
    expect(h.writes.single.$2['p_confirm_zero_net'], true);
    expect(find.text('순액 0 · 이체 없이 마감'), findsOneWidget);
    expect(find.text('내 수령 확인'), findsNothing);
  });

  testWidgets('blocked-and-reload: role revoked while dialog open', (
    tester,
  ) async {
    final h = (await tester.runAsync(() async => BatchFixture()))!;
    await h.open();
    await mount(tester, h, 390);
    await tap(tester, '묶음 열기');
    await tap(tester, '묶음 정산 시작');
    h.writerRole = 'viewer';
    await h.box
        .read(currentUserTripWorkspaceProvider(journey).notifier)
        .refreshSections({WorkspaceSection.members});
    await tester.pumpAndSettle();
    expect(find.text('확인하고 기록'), findsNothing);
    expect(h.access.members[writer]?.role, 'viewer');
    expect(find.text('정산 내역 변경'), findsOneWidget);
    await tap(tester, '돌아가기');
    expect(find.text('묶음 정산 시작'), findsNothing);
    expect(h.writes, isEmpty);
  });

  for (final issue in ['catalog', 'ledger', 'departed']) {
    testWidgets(
      'blocked-and-reload: $issue never displays a zero or an action',
      (tester) async {
        final h =
            (await tester.runAsync(() async {
              final fixture = BatchFixture(user: payer, stage: 'open');
              await fixture.open();
              return fixture;
            }))!;
        await mount(tester, h, 390);
        await tap(tester, '묶음 열기');
        h.catalogUnavailable = issue == 'catalog';
        h.offline = issue == 'ledger';
        h.payerDeparted = issue == 'departed';
        await tester.runAsync(
          () => h.box
              .read(currentUserTripWorkspaceProvider(journey).notifier)
              .refreshSections({
                WorkspaceSection.members,
                WorkspaceSection.expenses,
              }),
        );
        await tester.pumpAndSettle();
        expect(find.text('내 수령 확인'), findsNothing);
        expect(find.textContaining('KRW 0'), findsNothing);
        expect(find.text('정산 내역 다시 조회'), findsOneWidget);
        expect(h.writes, isEmpty);
      },
    );
  }

  test(
    'a late receipt cannot refresh a replacement A-B-A generation',
    () async {
      final h = BatchFixture(user: payer, stage: 'open');
      await h.open();
      final provider = settlementBatchProvider(journey);
      h.box.listen(provider, (_, __) {});
      final original = h.access;
      final b = original.read.snapshot.batch!;
      h.hold = Completer();
      final work = h.box.read(provider.notifier).submit(original, (
        operation: BatchOperation.confirm,
        preview: null,
        batch: b,
        transfer: b.transfers.single,
        reason: null,
      ));
      await h.started.future.timeout(const Duration(seconds: 2));
      final actor = h.box.read(h.session.notifier);
      actor.state = WorkspaceViewerIdentity(userId: debtor, generation: 2);
      await h.open();
      actor.state = WorkspaceViewerIdentity(userId: payer, generation: 3);
      await h.open();
      final reads = h.snapshots;
      h.hold!.complete();
      await work;
      expect(h.snapshots, reads);
      expect(h.box.read(provider).busy, false);
      expect(h.box.read(provider).error, isNull);
    },
  );

  testWidgets('cancel-resume: owner requests, actual recipient acknowledges', (
    tester,
  ) async {
    final h =
        (await tester.runAsync(() async {
          final fixture = BatchFixture(stage: 'closed');
          await fixture.open();
          return fixture;
        }))!;
    await mount(tester, h, 402);
    await tap(tester, '묶음 열기');
    await tap(tester, '묶음 취소 요청');
    await tap(tester, '확인하고 기록');
    expect(find.text('진행 중 · 취소 동의 대기'), findsOneWidget);
    expect(find.text('반환 완료 확인'), findsNothing);
    await tap(tester, '닫기');
    await tester.runAsync(() async {
      h.box.read(h.session.notifier).state = WorkspaceViewerIdentity(
        userId: payer,
        generation: 2,
      );
      await h.open();
    });
    await tap(tester, '묶음 열기');
    await tap(tester, '반환 완료 확인');
    await capture(tester, 'reversal-consent');
    await tap(tester, '확인하고 기록');
    expect(h.writes.map((x) => x.$1), [
      'request_batch_cancel',
      'ack_batch_reversal',
    ]);
    expect(h.writes.last.$2['p_reason'], 'returned');
    expect(find.text('이력 · 취소 완료'), findsOneWidget);
  });

  test(
    'blocked-and-reload: nonrecipient cannot force, unknown replays exactly once',
    () async {
      final h = BatchFixture(user: debtor, stage: 'open');
      await h.open();
      final provider = settlementBatchProvider(journey);
      h.box.listen(provider, (_, __) {});
      BatchIntent intent() {
        final b = h.access.read.snapshot.batch!;
        return (
          operation: BatchOperation.confirm,
          preview: null,
          batch: b,
          transfer: b.transfers.single,
          reason: null,
        );
      }

      await h.box.read(provider.notifier).submit(h.access, intent());
      expect(h.box.read(provider).error, ExpenseWriteError.denied);
      expect(h.writes, isEmpty);
      h.box.read(h.session.notifier).state = WorkspaceViewerIdentity(
        userId: payer,
        generation: 2,
      );
      await h.open();
      h.hold = Completer();
      h.lose = true;
      final vm = h.box.read(provider.notifier);
      final shown = h.access, receive = intent();
      final pending = vm.submit(shown, receive);
      await h.started.future.timeout(const Duration(seconds: 2));
      await vm.submit(shown, receive);
      expect(h.writes, hasLength(1));
      h.hold!.complete();
      await pending;
      expect(h.box.read(provider).error, ExpenseWriteError.unknown);
      await vm.submit(shown, receive);
      expect(h.writes.last.$2, h.writes.first.$2);
      expect(h.applied, hasLength(1));
      expect(h.access.read.snapshot.batchHistory.single.state, 'closed');
    },
  );
  testWidgets(
    'unchanged refetch retains the exact retry; changing sessions drops it',
    (tester) async {
      final h = (await tester.runAsync(() async => _UnconfirmedFixture()))!;
      await h.open();
      await mount(tester, h, 402);
      await tap(tester, '묶음 열기');
      await tap(tester, '반환 완료 확인');
      await tap(tester, '확인하고 기록');
      final p = settlementBatchProvider(journey);
      final key = h.writes.single.$2['p_request_id'];
      await tap(tester, '정산 내역 다시 조회');
      expect(h.writes, hasLength(1));
      expect(h.applied, isEmpty);
      expect(h.box.read(p).retryOnly?.requestId, key);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '수령 기록 착오 확인'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '반환 완료 확인'),
            )
            .onPressed,
        isNotNull,
      );
      h.box.read(h.session.notifier).state = WorkspaceViewerIdentity(
        userId: debtor,
        generation: 2,
      );
      await h.open();
      await tester.pumpAndSettle();
      expect(h.box.read(p).retryOnly, isNull);
      expect(find.text('현재 계정으로 다시 열어 주세요.'), findsOneWidget);
      expect(find.text('반환 완료 확인'), findsNothing);
      expect(h.writes, hasLength(1));
    },
  );
  testWidgets(
    'retained request disables an already-open alternative and refetch never writes',
    (tester) async {
      final h =
          (await tester.runAsync(
            () async => BatchFixture(user: payer, stage: 'cancelling'),
          ))!;
      await h.open();
      await mount(tester, h, 402);
      await tap(tester, '묶음 열기');
      await tap(tester, '수령 기록 착오 확인');
      final p = settlementBatchProvider(journey);
      final b = h.access.read.snapshot.batch!;
      h.malformed = {'changed': true};
      await h.box.read(p.notifier).submit(h.access, (
        operation: BatchOperation.reverse,
        preview: null,
        batch: b,
        transfer: b.transfers.single,
        reason: 'returned',
      ));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '확인하고 기록'))
            .onPressed,
        isNull,
      );
      expect(h.writes, hasLength(1));
      await tap(tester, '돌아가기');
      await tap(tester, '정산 내역 다시 조회');
      expect(h.writes, hasLength(1));
      expect(h.applied, hasLength(1));
      expect(find.text('이력 · 취소 완료'), findsOneWidget);
      expect(find.text(ExpenseWriteError.unknown.message), findsNothing);
      expect(h.box.read(p).retryOnly, isNull);
    },
  );

  for (final proof in [
    _Proof.wrongSource,
    _Proof.wrongTransfer,
    _Proof.missingSource,
  ]) {
    testWidgets(
      'active proof $proof revokes an open confirmation before any write',
      (tester) async {
        final h = (await tester.runAsync(() async => _ProofFixture()))!;
        await h.open();
        await mount(tester, h, 402);
        await tap(tester, '묶음 열기');
        await tap(tester, '내 수령 확인');
        expect(find.text('확인하고 기록'), findsOneWidget);
        final shown = h.access;
        final batch = shown.read.snapshot.batch!;
        h.proof = proof;
        await h.box
            .read(currentUserTripWorkspaceProvider(journey).notifier)
            .refreshSections({WorkspaceSection.expenses});
        await tester.pumpAndSettle();
        expect(find.text('확인하고 기록'), findsNothing);
        expect(find.text('정산 내역 변경'), findsOneWidget);
        await tap(tester, '돌아가기');
        expect(find.text('내 수령 확인'), findsNothing);
        expect(find.text('묶음 정산 시작'), findsNothing);
        expect(find.textContaining('미수령'), findsNothing);
        expect(find.text('정산 내역 다시 조회'), findsOneWidget);
        final p = settlementBatchProvider(journey);
        await h.box.read(p.notifier).submit(shown, (
          operation: BatchOperation.confirm,
          preview: null,
          batch: batch,
          transfer: batch.transfers.single,
          reason: null,
        ));
        expect(h.box.read(p).error, ExpenseWriteError.denied);
        final current = h.access;
        expect(checkedBatchAccess(current, payer, journey), isNull);
        final latestBatch = current.read.snapshot.batch!;
        await h.box.read(p.notifier).submit(current, (
          operation: BatchOperation.confirm,
          preview: null,
          batch: latestBatch,
          transfer: latestBatch.transfers.single,
          reason: null,
        ));
        expect(h.box.read(p).error, ExpenseWriteError.denied);
        expect(h.previews, 0);
        expect(h.writes, isEmpty);
        expect(h.applied, isEmpty);
      },
    );
  }

  testWidgets(
    'malformed reply keeps the original reversal intent until reconciliation',
    (tester) async {
      final h =
          (await tester.runAsync(
            () async => BatchFixture(user: payer, stage: 'cancelling'),
          ))!;
      await h.open();
      await mount(tester, h, 402);
      await tap(tester, '묶음 열기');
      h.malformed = {'changed': true};
      await tap(tester, '반환 완료 확인');
      await tap(tester, '확인하고 기록');
      expect(find.text(ExpenseWriteError.unknown.message), findsOneWidget);
      expect(h.writes, hasLength(1));
      final first = h.writes.single.$2;
      final alternative = find.widgetWithText(OutlinedButton, '수령 기록 착오 확인');
      expect(tester.widget<OutlinedButton>(alternative).onPressed, isNull);
      await tester.ensureVisible(alternative);
      await tester.pumpAndSettle();
      await capture(tester, 'retained-reversal');
      await tester.ensureVisible(alternative);
      await tester.tap(alternative);
      await tester.pumpAndSettle();
      expect(find.text('확인하고 기록'), findsNothing);
      await tap(tester, '닫기');
      await tap(tester, '묶음 열기');
      expect(tester.widget<OutlinedButton>(alternative).onPressed, isNull);
      expect(h.writes, hasLength(1));
      h.malformed = null;
      await tap(tester, '반환 완료 확인');
      await tap(tester, '확인하고 기록');
      expect(h.writes, hasLength(2));
      expect(h.writes.last.$2, first);
      expect(h.applied, hasLength(1));
      expect(find.text('이력 · 취소 완료'), findsOneWidget);
    },
  );
}

Future<void> mount(
  WidgetTester t,
  ExpenseFixture h,
  int width, {
  bool dark = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(
    width.toDouble(),
    width == 402
        ? 874
        : width == 320
        ? 640
        : 840,
  );
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: RepaintBoundary(
        key: const ValueKey('batch-capture'),
        child: MaterialApp(
          theme: dark ? darkTheme : lightTheme,
          debugShowCheckedModeBanner: false,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(
                    width == 320 || width == 768 ? 1.6 : 1,
                  ),
                ),
                child: child!,
              ),
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () =>
                            showSettlementBatchSheet(context, tripId: journey),
                    child: const Text('묶음 열기'),
                  ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String text) async {
  final f = find.text(text);
  expect(f, findsOneWidget);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> capture(WidgetTester t, String name) async {
  const path = String.fromEnvironment('BATCH_UI_DIR');
  if (path.isEmpty) return;
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('batch-capture')),
  );
  await t.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(path).create(recursive: true);
      await File('$path/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
