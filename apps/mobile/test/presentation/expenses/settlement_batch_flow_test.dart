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
import 'package:moyeo/presentation/expenses/screens/settle_screen.dart';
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

// Exercise the sheet with only the retained request after an unchanged read.
class _ClearedError extends SettlementBatchController {
  @override
  Future<void> reload() async {
    await super.reload();
    state = (busy: state.busy, error: null, retryOnly: state.retryOnly);
  }
}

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

  final fourth = id(7);
  final mixed = [
    (payer, writer, 20000),
    (writer, payer, 8000),
    (debtor, fourth, 4000),
  ];

  for (final width in [466, 390]) {
    for (final scale in [1.0, 1.1, 1.2]) {
      final size = '$width-$scale';
      testWidgets('incoming: full names and amounts before expenses $size', (
        t,
      ) async {
        const twin = '함께여행을준비한친구';
        final h =
            (await t.runAsync(
              () async => PreviewFixture(
                [
                  (payer, writer, 172500000),
                  (debtor, writer, 156000000),
                  (fourth, writer, 160500000),
                ],
                names: {payer: twin, debtor: twin, fourth: '서울에서출발한아주긴이름의동행'},
              ),
            ))!;
        await h.open();
        await mount(t, h, width, scale: scale, dark: width == 390);
        await tap(t, '묶음 열기');
        await capture(t, 'incoming-$size');
        final heading = find.text('나에게 돈을 줄 사람');
        final total = find.text('내가 받을 돈');
        expect(heading.hitTestable(), findsOneWidget);
        expect(total.hitTestable(), findsOneWidget);
        expect(find.text('내가 보낼 돈'), findsNothing);
        expect(find.text('다른 사람끼리 주고받을 돈'), findsNothing);
        for (final (name, value) in [
          ('$twin (1)', '172,500,000원'),
          ('$twin (2)', '156,000,000원'),
          ('서울에서출발한아주긴이름의동행', '160,500,000원'),
        ]) {
          final label = find.text(name);
          final amount = find.text(value);
          final rect = t.getRect(amount);
          expect(rect.left, greaterThan(t.getRect(label).right));
          expect(rect.center.dy, closeTo(t.getCenter(label).dy, 1));
          expect(rect.top, greaterThan(t.getBottomLeft(heading).dy));
          expect(rect.bottom, lessThan(t.getTopLeft(total).dy));
          expect(
            t.renderObject<RenderParagraph>(label).didExceedMaxLines,
            isFalse,
          );
          expectSingleLineAmount(t, amount);
        }
        final sum = find.text('489,000,000원');
        expect(sum, findsNWidgets(2));
        expect(t.getCenter(sum.first).dy, closeTo(t.getCenter(total).dy, 1));
        expect(
          t.getTopLeft(sum.last).dy,
          greaterThan(t.getBottomLeft(find.text('이번에 정산할 경비 3건')).dy),
        );
        expect(h.writes, isEmpty);
      });
    }
  }

  for (final me in [writer, payer]) {
    final receiving = me == writer;
    testWidgets(
      'offset bills separate my ${receiving ? 'credit' : 'debt'} from others',
      (t) async {
        final h =
            (await t.runAsync(() async => PreviewFixture(mixed, user: me)))!;
        await h.open();
        await mount(t, h, 390, scale: 1.2);
        await tap(t, '묶음 열기');
        await capture(t, receiving ? 'mixed-in' : 'mixed-out');
        expect(find.text('다른 사람끼리 주고받을 돈'), findsOneWidget);
        expect(find.text('동행 3 → 동행 4'), findsOneWidget);
        expect(find.text('4,000원'), findsOneWidget);
        expect(find.text('각자 나눠 낼 돈의 합'), findsOneWidget);
        expect(find.text('32,000원'), findsOneWidget);
        expect(find.text('16,000원'), findsNothing);
        if (receiving) {
          expect(find.text('동행 2'), findsOneWidget);
          final mine = find.text('내가 받을 돈');
          final money = find.text('12,000원');
          expect(money, findsNWidgets(2));
          expect(t.getCenter(money.last).dy, closeTo(t.getCenter(mine).dy, 1));
          expect(find.text('내가 보낼 돈'), findsNothing);
          await tap(t, '묶음 정산 시작');
          expect(find.text('기록 전'), findsOneWidget);
          expect(money, findsNWidgets(2));
          expect(find.text('32,000원'), findsOneWidget);
        } else {
          expect(find.text('내가 보낼 돈'), findsOneWidget);
          expect(find.text('동행 2 (나) → 동행 1'), findsOneWidget);
          expect(find.text('12,000원'), findsOneWidget);
          expect(find.text('나에게 돈을 줄 사람'), findsNothing);
          expect(find.text('내가 받을 돈'), findsNothing);
          expect(find.text('묶음 정산 시작'), findsNothing);
        }
        expect(h.writes, isEmpty);
      },
    );
  }

  testWidgets('paying only: keep both people without a receipt total', (
    t,
  ) async {
    final h = (await t.runAsync(() async => BatchFixture(user: debtor)))!;
    await h.open();
    await mount(t, h, 390, dark: true, scale: 1.2);
    await tap(t, '묶음 열기');
    await capture(t, 'outgoing');
    expect(find.text('내가 보낼 돈'), findsOneWidget);
    expect(find.text('동행인 (나) → 결제자'), findsOneWidget);
    expect(find.text('1,025원'), findsNWidgets(2));
    expect(find.text('내가 받을 돈'), findsNothing);
    expect(find.text('다른 사람끼리 주고받을 돈'), findsNothing);
    expect(find.text('묶음 정산 시작'), findsNothing);
    expect(h.writes, isEmpty);
  });

  testWidgets('others only: no personal total or payment section', (t) async {
    final h = (await t.runAsync(() async => BatchFixture()))!;
    await h.open();
    await mount(t, h, 390);
    await tap(t, '묶음 열기');
    await capture(t, 'others');
    expect(find.text('동행인 → 결제자'), findsOneWidget);
    expect(find.text('1,025원'), findsNWidgets(2));
    expect(find.text('내가 받을 돈'), findsNothing);
    expect(find.text('나에게 돈을 줄 사람'), findsNothing);
    expect(find.text('내가 보낼 돈'), findsNothing);
  });

  testWidgets('net zero still shows all unpaid shares', (t) async {
    final h = (await t.runAsync(() async => BatchFixture(offset: true)))!;
    await h.open();
    await mount(t, h, 466, scale: 1.2);
    await tap(t, '묶음 열기');
    await capture(t, 'offset');
    expect(find.text('서로 주고받을 돈이 없어요.'), findsOneWidget);
    expect(find.text('내가 받을 돈'), findsNothing);
    expect(find.text('내가 보낼 돈'), findsNothing);
    expect(find.text('다른 사람끼리 주고받을 돈'), findsNothing);
    expect(find.text('2,050원'), findsOneWidget);
    expect(h.writes, isEmpty);
  });

  testWidgets('USD preserves cents, trailing zeroes and full total', (t) async {
    final h =
        (await t.runAsync(
          () async => PreviewFixture([
            (payer, writer, 12345678999),
            (debtor, writer, 145),
            (fourth, writer, 3600),
          ], currency: 'USD'),
        ))!;
    await h.open();
    await mount(t, h, 466, scale: 1.2);
    await tap(t, '묶음 열기');
    await capture(t, 'usd');
    for (final value in ['123,456,789.99 USD', '1.45 USD', '36.00 USD']) {
      expectSingleLineAmount(t, find.text(value));
    }
    final total = find.text('123,456,827.44 USD');
    expect(total, findsNWidgets(2));
    expectSingleLineAmount(t, total.first);
    expectSingleLineAmount(t, total.last);
  });

  testWidgets('45 bills: scroll to last expense and all confirmation actions', (
    t,
  ) async {
    final people = [payer, debtor, fourth];
    final h =
        (await t.runAsync(
          () async => PreviewFixture([
            for (var i = 0; i < 45; i++)
              (people[i % 3], writer, 1000 + (i * 17 % 210) * 100),
          ]),
        ))!;
    await h.openLargePage(t);
    await mount(t, h, 466, scale: 1.2);
    await tap(t, '묶음 열기');
    await t.scrollUntilVisible(find.text('묶음 정산 시작'), 280);
    await tap(t, '묶음 정산 시작');
    await capture(t, '45-top');
    await t.scrollUntilVisible(find.text('닫기'), 280);
    await t.pumpAndSettle();
    await capture(t, '45-end');
    var y = 0.0;
    for (final text in ['식사 45', '확인하고 기록', '돌아가기', '닫기']) {
      final target = find.text(text).hitTestable();
      expect(target, findsOneWidget);
      expect(t.getCenter(target).dy, greaterThan(y));
      y = t.getCenter(target).dy;
    }
    await tap(t, '돌아가기');
    expect(find.text('확인하고 기록'), findsNothing);
    await t.scrollUntilVisible(find.text('닫기'), 280);
    await tap(t, '닫기');
    expect(find.byType(BottomSheet), findsNothing);
    expect(h.writes, isEmpty);
  });

  testWidgets('retry warning survives reload without the error banner', (
    t,
  ) async {
    final h = (await t.runAsync(() async => _UnconfirmedFixture()))!;
    await h.open();
    final box = ProviderContainer(
      parent: h.box,
      overrides: [settlementBatchProvider.overrideWith(_ClearedError.new)],
    );
    addTearDown(box.dispose);
    await mount(t, h, 390, container: box);
    await tap(t, '묶음 열기');
    await tap(t, '돈을 돌려줬어요');
    await tap(t, '확인하고 기록');
    expect(find.text(ExpenseWriteError.unknown.message), findsOneWidget);
    await tap(t, '정산 내역 다시 불러오기');
    expect(find.text(ExpenseWriteError.unknown.message), findsNothing);
    expect(find.textContaining('기록됐는지 확인하지 못했어요.'), findsOneWidget);
    expect(
      box.read(settlementBatchProvider(journey)).retryOnly?.requestId,
      h.writes.single.$2['p_request_id'],
    );
    await tap(t, '닫기');
    // 닫힌 창의 상태를 치우는 0초짜리 타이머까지 끝낸다.
    await t.pump(Duration.zero);
  });

  testWidgets('signed-out sheet does not touch a client or show any money', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentWorkspaceViewerProvider.overrideWithValue(null)],
        child: MaterialApp(
          theme: lightTheme,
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
    expect(find.textContaining(RegExp(r'\d원')), findsNothing);
    expect(find.text('돈을 받았어요'), findsNothing);
  });
  testWidgets('visible member labels agree on the board, route and receipt', (
    tester,
  ) async {
    final h = (await tester.runAsync(() async => _NamesFixture()))!;
    await h.open();
    final labels = SettlementMemberLabels.of(h.access.workspace);
    expect(labels.label(writer), '이름 없는 멤버');
    expect(labels.label(id(99)), '이전 멤버');
    expect(labels.label(null), '이전 멤버');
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
    expect(find.text('내가 받을 돈'), findsOneWidget);
    expect(find.text('동행인 (2)에게서'), findsOneWidget);
    await capture(tester, 'normalized-board');
    await tap(tester, '정산하기');
    expect(find.textContaining('동행인 (2) → 동행인 (1) 1,025원'), findsOneWidget);
    await tap(tester, '받았어요');
    expect(find.textContaining('동행인 (2)에게 1,025원을'), findsOneWidget);
    await capture(tester, 'normalized-confirmation');
    expect(find.textContaining(payer), findsNothing);
    expect(find.textContaining(debtor), findsNothing);
    expect(h.writes, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, '받았어요'));
    await tester.pumpAndSettle();
    expect(h.writes.single.$2['p_transfer_id'], id(74));
  });
  Future<void> openSettle(WidgetTester tester, ExpenseFixture h) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.box,
        child: MaterialApp(
          theme: lightTheme,
          home: SettleScreen(tripId: journey),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('정산 화면은 이름이 같은 두 사람의 금액을 소수 자리까지 따로 적는다', (tester) async {
    final h =
        (await tester.runAsync(() async {
          final fixture = PreviewFixture(
            [(debtor, payer, 1000), (writer, payer, 2050)],
            user: payer,
            currency: 'USD',
            names: {debtor: '동명이인', writer: '동명이인', payer: '결제자'},
          );
          await fixture.open();
          return fixture;
        }))!;
    final names = SettlementMemberLabels.of(h.access.workspace);
    await openSettle(tester, h);
    expect(find.text('30.50 USD'), findsOneWidget);
    for (final (who, amount) in [
      (debtor, '10.00 USD'),
      (writer, '20.50 USD'),
    ]) {
      expect(
        find.descendant(
          of:
              find
                  .ancestor(
                    of: find.text(names.label(who)),
                    matching: find.byType(Row),
                  )
                  .first,
          matching: find.text(amount),
        ),
        findsOneWidget,
      );
    }
    expect(names.label(debtor), isNot(names.label(writer)));
    expect(find.text('정산은 여행장이 시작할 수 있어요.'), findsOneWidget);
    expect(h.writes, isEmpty);
  });

  group('답을 잃어도 두 번 정산하지 않는다', () {
    Future<BatchFixture> settling(
      WidgetTester tester, {
      String? user,
      String stage = 'pending',
    }) async {
      final h =
          (await tester.runAsync(() async {
            final fixture = BatchFixture(user: user, stage: stage);
            await fixture.open();
            return fixture;
          }))!;
      await openSettle(tester, h);
      return h;
    }

    Future<void> yes(WidgetTester tester, String label) async {
      await tester.tap(find.widgetWithText(FilledButton, label));
      await tester.pumpAndSettle();
    }

    const unknown = '기록됐는지 확인하지 못했어요';

    testWidgets('정산 시작을 다시 눌러도 같은 요청이라 정산은 하나다', (tester) async {
      final h = await settling(tester);
      h.lose = true;
      await tap(tester, '이 금액으로 정산하기');
      await yes(tester, '정산 시작');
      expect(find.textContaining(unknown), findsOneWidget);
      expect(h.applied, hasLength(1));

      await tap(tester, '이 금액으로 정산하기');
      await yes(tester, '정산 시작');
      expect(h.writes, hasLength(2));
      expect(h.writes.last.$2, h.writes.first.$2);
      expect(h.applied, hasLength(1));
      expect(find.textContaining(unknown), findsNothing);
      expect(find.text('이 금액으로 정산하기'), findsNothing);
      expect(find.text('이 글 보내기'), findsOneWidget);
    });

    testWidgets('나갔다 다시 들어와 눌러도 받은 돈은 한 번만 기록한다', (tester) async {
      final h = await settling(tester, user: payer, stage: 'open');
      h.lose = true;
      await tap(tester, '받았어요');
      await yes(tester, '받았어요');
      await tester.pumpWidget(const SizedBox());
      await openSettle(tester, h);
      expect(find.textContaining(unknown), findsOneWidget);

      await tap(tester, '받았어요');
      await yes(tester, '받았어요');
      expect(h.writes, hasLength(2));
      expect(h.writes.last.$2, h.writes.first.$2);
      expect(h.applied, hasLength(1));
      expect(find.text('정산이 끝났어요'), findsOneWidget);
    });

    testWidgets('받은 돈이 기록됐는지 모르는 동안은 보내 달라는 글을 보내지 않는다', (tester) async {
      final shared = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          shared.add(call.arguments['text'] as String);
          return 'done';
        },
      );
      final h = await settling(tester, user: payer, stage: 'open');
      h.lose = true;
      await tap(tester, '받았어요');
      await yes(tester, '받았어요');
      await tap(tester, '이 글 보내기');
      expect(shared, isEmpty);

      await tap(tester, '다시 확인하기');
      expect(h.writes, hasLength(1));
      expect(find.text('정산이 끝났어요'), findsOneWidget);
      expect(find.text('이 글 보내기'), findsNothing);
    });

    testWidgets('글을 보내기 직전에 다시 읽어 그사이 받은 돈은 달라고 하지 않는다', (tester) async {
      final shared = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          shared.add(call.arguments['text'] as String);
          return 'done';
        },
      );
      final h = await settling(tester, stage: 'open');
      await tester.ensureVisible(find.text('이 글 보내기'));
      await tester.pumpAndSettle();
      final send = tester.getCenter(find.text('이 글 보내기'));
      await tester.tapAt(send);
      await tester.tapAt(send);
      await tester.pumpAndSettle();
      expect(shared.single, contains('동행인 → 결제자 1,025원'));

      h.offline = true;
      await tap(tester, '이 글 보내기');
      expect(shared, hasLength(1));
      h.offline = false;
    });

    testWidgets('그사이 모두 받았으면 글을 보내지 않고 끝났다고 한다', (tester) async {
      final shared = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          shared.add(call.arguments['text'] as String);
          return 'done';
        },
      );
      final h = await settling(tester, stage: 'open');
      // 받은 사람이 자기 휴대폰에서 받았다고 눌렀다.
      h
        ..stage = 'closed'
        ..version = 2
        ..revision += 1;
      await tap(tester, '이 글 보내기');
      expect(shared, isEmpty);
      expect(find.text('정산이 끝났어요'), findsOneWidget);
    });

    for (final (what, stage, reason, words) in [
      ('취소됐으면', 'cancelling', null, '정산을 취소하고 있어요'),
      ('멤버가 떠났으면', 'review', 'departed', '멤버나 경비를 먼저 확인해야'),
    ]) {
      testWidgets('그사이 $what 돈을 보내 달라는 글을 보내지 않는다', (tester) async {
        final shared = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (call) async {
            shared.add(call.arguments['text'] as String);
            return 'done';
          },
        );
        final h = await settling(tester, stage: 'open');
        h
          ..stage = stage
          ..reviewReason = reason
          ..version = 2
          ..revision += 1;
        await tap(tester, '이 글 보내기');
        expect(shared, isEmpty);
        expect(find.text('그사이 정산이 바뀌어 글을 보내지 않았어요.'), findsOneWidget);
        expect(find.textContaining(words), findsOneWidget);
      });
    }

    for (final (who, stage, press, confirm) in [
      (payer, 'open', '받았어요', '받았어요'),
      (writer, 'pending', '이 금액으로 정산하기', '정산 시작'),
    ]) {
      testWidgets('다른 사람이 먼저 바꿔 $confirm 거절되면 기록하지 않았다고 한다', (tester) async {
        final h = await settling(tester, user: who, stage: stage);
        h.stale = true;
        await tap(tester, press);
        // 거절된 뒤 내역을 다시 읽는 동안 화면은 기다리는 그림으로 바뀐다.
        h.page = Completer<void>();
        await tester.tap(find.widgetWithText(FilledButton, confirm));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        h.page!.complete();
        await tester.pumpAndSettle();
        expect(h.applied, isEmpty);
        expect(find.textContaining('방금 누른 것은 기록하지 않았어요'), findsOneWidget);

        h
          ..stale = false
          ..page = null;
        await tap(tester, press);
        await yes(tester, confirm);
        expect(h.applied, hasLength(1));
        expect(find.textContaining('기록하지 않았어요'), findsNothing);
      });
    }

    testWidgets('연달아 눌러도 확인 창과 기록은 하나다', (tester) async {
      final h = await settling(tester, user: payer, stage: 'open');
      final button = tester.getCenter(find.text('받았어요'));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      final confirm = tester.getCenter(
        find.widgetWithText(FilledButton, '받았어요'),
      );
      await tester.tapAt(confirm);
      await tester.tapAt(confirm);
      await tester.pumpAndSettle();
      expect(h.writes, hasLength(1));
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  testWidgets('확인이 필요한 옛 경비가 있으면 그것이 까닭이라고 말한다', (tester) async {
    final h =
        (await tester.runAsync(() async {
          final fixture = BatchFixture()..legacy = true;
          await fixture.open();
          return fixture;
        }))!;
    await openSettle(tester, h);
    expect(find.textContaining('금액을 한 번 확인해야 해요'), findsOneWidget);
    expect(find.text('정산 내역을 불러오지 못했어요.'), findsNothing);
  });

  testWidgets('정산을 취소하는 동안 끝났다고 하지 않고 내역으로 보낸다', (tester) async {
    final h =
        (await tester.runAsync(() async {
          final fixture = BatchFixture(user: payer, stage: 'cancelling');
          await fixture.open();
          return fixture;
        }))!;
    await openSettle(tester, h);
    expect(find.text('정산이 끝났어요'), findsNothing);
    await tester.tap(find.text('정산 내역 보기'));
    await tester.pumpAndSettle();
    expect(find.text('돈을 돌려줬어요'), findsOneWidget);
    expect(h.writes, isEmpty);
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
        matching: find.text('정산하기'),
      );
      expect(entry, findsOneWidget);
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text('받은 돈 표시'), findsOneWidget);
      // 위의 합계와 사람 한 줄.
      expect(find.text('1,025원'), findsNWidgets(2));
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
      expect(find.text('돈을 받았어요'), findsOneWidget);
      expect(find.text('묶음 취소 요청'), findsNothing);
      await capture(tester, 'receipt-$size');
      await tap(tester, '돈을 받았어요');
      expect(h.writes, isEmpty);
      await tap(tester, '확인하고 기록');
      expect(h.writes.single.$1, 'confirm_settlement_transfer');
      expect(find.text('돈을 받았어요'), findsNothing);
      expect(find.text('지난 정산 · 정산 완료'), findsOneWidget);
      if (size == 402) await capture(tester, 'closed-402');
      await tap(tester, '닫기');
      await tap(tester, '묶음 열기');
      expect(find.text('돈을 받았어요'), findsNothing);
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
      expect(find.text('진행 중 · 아직 받은 기록이 없어요'), findsOneWidget);
      expect(find.text('돈을 받았어요'), findsNothing);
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
    await tap(tester, '돈을 보내지 않고 정산 마치기');
    await capture(tester, 'zero-consent');
    expect(h.writes, isEmpty);
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    await capture(tester, 'zero-consent-actions');
    await tap(tester, '돌아가기');
    expect(h.writes, isEmpty);
    await tap(tester, '돈을 보내지 않고 정산 마치기');
    await tap(tester, '확인하고 기록');
    expect(h.writes.single.$2['p_confirm_zero_net'], true);
    expect(find.text('주고받을 돈이 없어 정산을 마쳤어요.'), findsOneWidget);
    expect(find.text('돈을 받았어요'), findsNothing);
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
    expect(find.text('다시 확인해 주세요'), findsOneWidget);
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
        expect(find.text('돈을 받았어요'), findsNothing);
        expect(find.textContaining(RegExp(r'(^|[^\d,])0원')), findsNothing);
        expect(find.text('정산 내역 다시 불러오기'), findsOneWidget);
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
    expect(find.text('진행 중 · 취소 동의를 기다려요'), findsOneWidget);
    expect(find.text('돈을 돌려줬어요'), findsNothing);
    await tap(tester, '닫기');
    await tester.runAsync(() async {
      h.box.read(h.session.notifier).state = WorkspaceViewerIdentity(
        userId: payer,
        generation: 2,
      );
      await h.open();
    });
    await tap(tester, '묶음 열기');
    await tap(tester, '돈을 돌려줬어요');
    await capture(tester, 'reversal-consent');
    await tap(tester, '확인하고 기록');
    expect(h.writes.map((x) => x.$1), [
      'request_batch_cancel',
      'ack_batch_reversal',
    ]);
    expect(h.writes.last.$2['p_reason'], 'returned');
    expect(find.text('지난 정산 · 취소 완료'), findsOneWidget);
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
      await tap(tester, '돈을 돌려줬어요');
      await tap(tester, '확인하고 기록');
      final p = settlementBatchProvider(journey);
      final key = h.writes.single.$2['p_request_id'];
      await tap(tester, '정산 내역 다시 불러오기');
      expect(h.writes, hasLength(1));
      expect(h.applied, isEmpty);
      expect(h.box.read(p).retryOnly?.requestId, key);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '받았다고 잘못 기록했어요'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '돈을 돌려줬어요'),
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
      expect(find.text('돈을 돌려줬어요'), findsNothing);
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
      await tap(tester, '받았다고 잘못 기록했어요');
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
      await tap(tester, '정산 내역 다시 불러오기');
      expect(h.writes, hasLength(1));
      expect(h.applied, hasLength(1));
      expect(find.text('지난 정산 · 취소 완료'), findsOneWidget);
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
        await tap(tester, '돈을 받았어요');
        expect(find.text('확인하고 기록'), findsOneWidget);
        final shown = h.access;
        final batch = shown.read.snapshot.batch!;
        h.proof = proof;
        await h.box
            .read(currentUserTripWorkspaceProvider(journey).notifier)
            .refreshSections({WorkspaceSection.expenses});
        await tester.pumpAndSettle();
        expect(find.text('확인하고 기록'), findsNothing);
        expect(find.text('다시 확인해 주세요'), findsOneWidget);
        await tap(tester, '돌아가기');
        expect(find.text('돈을 받았어요'), findsNothing);
        expect(find.text('묶음 정산 시작'), findsNothing);
        expect(find.textContaining('아직 받은 기록이 없어요'), findsNothing);
        expect(find.text('정산 내역 다시 불러오기'), findsOneWidget);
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
      await tap(tester, '돈을 돌려줬어요');
      await tap(tester, '확인하고 기록');
      expect(find.text(ExpenseWriteError.unknown.message), findsOneWidget);
      expect(h.writes, hasLength(1));
      final first = h.writes.single.$2;
      final alternative = find.widgetWithText(OutlinedButton, '받았다고 잘못 기록했어요');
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
      await tap(tester, '돈을 돌려줬어요');
      await tap(tester, '확인하고 기록');
      expect(h.writes, hasLength(2));
      expect(h.writes.last.$2, first);
      expect(h.applied, hasLength(1));
      expect(find.text('지난 정산 · 취소 완료'), findsOneWidget);
    },
  );
}

void expectSingleLineAmount(WidgetTester t, Finder amount) {
  final text = t.renderObject<RenderParagraph>(amount);
  final boxes = text.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.text.toPlainText().length),
  );
  expect(boxes.map((box) => box.top).toSet(), hasLength(1));
  expect(boxes.last.right, lessThanOrEqualTo(text.size.width + 0.5));
  expect(text.didExceedMaxLines, isFalse);
}

Future<void> mount(
  WidgetTester t,
  ExpenseFixture h,
  int width, {
  bool dark = false,
  double? scale,
  ProviderContainer? container,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(
    width.toDouble(),
    width == 466
        ? 678
        : width == 390 && scale != null
        ? 844
        : width == 402
        ? 874
        : width == 320
        ? 640
        : 840,
  );
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container ?? h.box,
      child: RepaintBoundary(
        key: const ValueKey('batch-capture'),
        child: MaterialApp(
          theme: dark ? darkTheme : lightTheme,
          debugShowCheckedModeBanner: false,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding:
                      width == 466
                          ? const EdgeInsets.only(right: 84, bottom: 34)
                          : MediaQuery.paddingOf(context),
                  textScaler: TextScaler.linear(
                    scale ?? (width == 320 || width == 768 ? 1.6 : 1),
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
