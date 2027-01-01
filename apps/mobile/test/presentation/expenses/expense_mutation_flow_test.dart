import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_detail_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_memo.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_split_viewmodel.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';

import '../profile/profile_mutation_fixture.dart';
import '../profile/profile_projection_fixture.dart' show me, uuid;
import 'expense_mutation_fixture.dart';
import '../../support/flutter_sdk.dart';

const _meal = Expense(
  id: expense,
  tripId: trip,
  title: '점심',
  totalAmount: 100,
  currency: 'KRW',
  fxRate: 1,
  amountBase: 100,
  paidBy: 'b',
  createdBy: 'a',
  visibility: ExpenseVisibility.trip,
  splitType: 'custom',
  expenseDate: date,
  note: ' {"memo":"점심 메모","extra":{"key":4}} ',
  payerType: 'individual',
  payMethod: 'cash',
  isDeposit: false,
  splitMembers: ['a', 'b'],
  splits: {'a': 60, 'b': 40},
  paymentType: 'personal',
);
const _members = [
  TripMember(id: 'a', name: '가', role: 'owner', status: 'accepted'),
  TripMember(id: 'b', name: '나', role: 'viewer', status: 'accepted'),
];

void main() {
  setUpAll(() async {
    final loader = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await loader.load();
    final icons = FontLoader('MaterialIcons')..addFont(
      File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView),
    );
    await icons.load();
  });
  for (final (day, sheet, expected) in [
    (19, false, '2026-12-20'),
    (22, false, '2026-12-22'),
    (23, false, '2026-12-23'),
    (24, false, '2026-12-20'),
    (22, true, '2026-12-20'),
  ]) {
    testWidgets('결제 날짜를 고르지 않고 등록: 12/$day 일정 연결=$sheet', (tester) async {
      final h =
          (await tester.runAsync(
            () async => ExpenseFixture(
              now: DateTime(2026, 12, day, 23, 59),
              endDate: '2026-12-23',
            ),
          ))!;
      await h.open();
      await _mount(
        tester,
        h,
        sheet
            ? AddExpenseBottomSheet(
              schedule: schedule,
              workspace: h.access.workspace,
            )
            : AddExpenseScreen(tripId: journey),
      );
      final fields = find.byType(TextField);
      if (!sheet) await tester.enterText(fields.first, '셋째 날 저녁');
      await tester.enterText(fields.at(sheet ? 1 : 2), '10.25');
      await tester.enterText(fields.at(sheet ? 2 : 3), '1300');
      await _tap(tester, sheet ? '경비 등록' : '등록 완료');
      expect(h.writes.single.$2['p_expense_date'], expected);
    });
  }

  test('lost-reply-and-exclusion: excluding the 40 payer leaves 40', () {
    final box = ProviderContainer();
    addTearDown(box.dispose);
    final provider = expenseSplitViewModelProvider(
      const ExpenseSplitKey(tripId: trip, expenseId: expense),
    );
    final actions = box.read(provider.notifier);
    actions.initialize(
      members: _members,
      totalMinor: BigInt.from(100),
      exponent: 0,
      shares: {'a': BigInt.from(60), 'b': BigInt.from(40)},
    );
    actions.toggleMember(memberId: 'b', expense: _meal, members: _members);
    actions.pushRemainderToPayer(_meal);
    expect(box.read(provider).remainder, BigInt.from(40));
    expect(box.read(provider).valid, isFalse);
  });

  test('form-roundtrip: settlement preserves padded JSON and note', () {
    final memo = jsonDecode(
      buildSettlementMemo(expense: _meal, settledSplits: const {}),
    );
    expect(memo['memo'], '점심 메모');
    expect(memo['extra'], {'key': 4});
  });

  test(
    'lost-reply-and-exclusion: A-B-A must not refresh replacement workspace',
    () async {
      final h = MutationFixture()..subscribe();
      await h.flush();
      final pending = h.actions.deleteExpense(expense);
      await h.deleteStarted.future.timeout(const Duration(seconds: 2));
      final viewer = h.container.read(identity.notifier);
      viewer.state = WorkspaceViewerIdentity(userId: uuid(8), generation: 2);
      await h.flush();
      viewer.state = const WorkspaceViewerIdentity(userId: me, generation: 3);
      await h.flush();
      h.allowDelete.complete(true);
      await pending;
      await h.flush();
      expect(h.refresh.started.isCompleted, isFalse);
      expect((h.profiles, h.pages), (3, 3));
    },
  );

  test('lost-reply-and-exclusion: 0.01, invalid input and no participants', () {
    final box = ProviderContainer();
    addTearDown(box.dispose);
    final p = expenseSplitViewModelProvider(
      const ExpenseSplitKey(tripId: trip, expenseId: expense),
    );
    final vm = box.read(p.notifier);
    vm.initialize(
      members: _members,
      totalMinor: BigInt.from(100),
      exponent: 2,
      shares: {'a': BigInt.from(60), 'b': BigInt.from(40)},
    );
    expect(box.read(p).valid, isTrue);
    for (final input in ['0.39', '0.399', '-1', 'NaN', '']) {
      vm.updateCustomAmount('b', input);
      expect(box.read(p).valid, isFalse);
    }
    vm.toggleMember(memberId: 'b', expense: _meal, members: _members);
    vm.toggleMember(memberId: 'a', expense: _meal, members: _members);
    expect(box.read(p).valid, isFalse);
  });

  for (final user in [writer, payer, debtor]) {
    testWidgets('form-roundtrip: only payer can receive and cancel $user', (
      tester,
    ) async {
      final h =
          (await tester.runAsync(() async => ExpenseFixture(user: user)))!;
      await _mount(
        tester,
        h,
        ExpenseDetailScreen(tripId: journey, expenseId: mealId),
      );
      final access = h.access;
      final row = access.read.byExpenseId[mealId]!;
      expect(access.canEdit(row), user == writer);
      expect(access.canConfirmDirectReceipt(row, debtor, true), user == payer);
      if (user != payer) {
        expect(find.text('직접 수납 확인'), findsNothing);
        await expectLater(
          _detail(h).toggleSettlement(access, debtor, true),
          throwsA(ExpenseWriteError.denied),
        );
        expect(h.writes, isEmpty);
        return;
      }
      await _capture(tester, 'receipt-before');
      await _tap(tester, '직접 수납 확인');
      await _capture(tester, 'receipt-after');
      expect(h.received, isTrue);
      expect(access.read.current, isFalse);
      await expectLater(
        _detail(h).toggleSettlement(access, debtor, true),
        throwsA(ExpenseWriteError.denied),
      );
      await _tap(tester, '수납 취소');
      expect(h.received, isFalse);
      expect(h.writes.map((w) => w.$1), [
        'set_direct_receipt',
        'set_direct_receipt',
      ]);
      expect(h.writes.map((w) => w.$2['p_expected_revision']), ['1', '2']);
      expect(h.writes.first.$2['p_user_id'], debtor);
      expect(find.text('직접 수납 확인'), findsOneWidget);
    });
  }

  test(
    'lost-reply-and-exclusion: malformed acknowledgements do not refresh',
    () async {
      final h = ExpenseFixture();
      await h.open();
      final before = h.snapshots;
      final good = {
        ...h.pair,
        'trip_id': journey,
        'expense_id': mealId,
        'changed': true,
        'affected_ids': [mealId],
      };
      for (final response in [
        {},
        good,
        {...good, 'changed': false},
        {...good, 'expense_id': writer},
        {...good, 'trip_id': payer},
        {...good, 'affected_ids': []},
        {
          ...good,
          'affected_ids': [mealId, mealId],
        },
        {...good, 'revision': 1},
        {...good, 'viewer_revision': '-1'},
      ]) {
        h.malformed = response;
        await expectLater(
          _detail(h).deleteExpense(h.access),
          throwsA(ExpenseWriteError.unknown),
        );
      }
      expect(h.snapshots, before);
      expect(h.writes.map((w) => w.$2['p_request_id']).toSet(), hasLength(1));
      h.malformed = null;
      await _detail(h).deleteExpense(h.access);
      expect(h.deleted, isTrue);
      expect(h.access.read.byExpenseId, isEmpty);
    },
  );

  test(
    'lost-reply-and-exclusion: delayed create replay and changed intent',
    () async {
      final h =
          ExpenseFixture()
            ..lose = true
            ..hold = Completer<void>();
      await h.open();
      final provider = expenseFormViewModelProvider(
        ExpenseFormKey(tripId: journey, surface: 'standard'),
      );
      h.box.listen(provider, (_, __) {});
      final form = h.box.read(provider.notifier)..initializeForCreate(
        currency: 'USD',
        expenseDate: '2026-12-20',
        paidBy: payer,
        splitMemberIds: [debtor],
      );
      Future<ExpenseSave?> submit(String title) => form.submit(
        access: h.access,
        title: title,
        amount: '10.25',
        rate: '100',
        note: '메모',
      );
      final first = submit('점심');
      await h.started.future.timeout(const Duration(seconds: 2));
      expect(await submit('점심'), isNull);
      h.hold!.complete();
      await expectLater(first, throwsA(ExpenseWriteError.unknown));
      h.malformed = '00000000-0000-0000-0000-000000000000';
      await expectLater(submit('점심'), throwsA(ExpenseWriteError.unknown));
      h.malformed = null;
      expect(await submit('점심'), ExpenseSave.confirmed);
      expect(h.writes, hasLength(3));
      expect(h.writes[0].$2, h.writes[2].$2);
      expect(h.writes.first.$2['p_participant_ids'], [debtor]);
      expect(h.writes.first.$2['p_paid_by'], payer);
      expect(h.inserted, hasLength(1));
    },
  );

  test(
    'lost-reply-and-exclusion: changed payload gets new key and private FX is required',
    () async {
      final h = ExpenseFixture()..lose = true;
      await h.open();
      final provider = expenseFormViewModelProvider(
        ExpenseFormKey(tripId: journey, surface: 'schedule'),
      );
      h.box.listen(provider, (_, __) {});
      final form = h.box.read(provider.notifier)..initializeForCreate(
        currency: 'USD',
        expenseDate: '2026-12-20',
        paidBy: payer,
        splitMemberIds: [debtor],
      );
      Future<ExpenseSave?> submit(String title, String rate) => form.submit(
        access: h.access,
        title: title,
        amount: '10.25',
        rate: rate,
        note: '메모',
      );
      await expectLater(submit('점심', ''), throwsA(ExpenseWriteError.unknown));
      h.malformed = 'bad';
      await expectLater(submit('저녁', ''), throwsA(ExpenseWriteError.unknown));
      expect(
        h.writes.first.$2['p_idempotency_key'],
        isNot(h.writes.last.$2['p_idempotency_key']),
      );
      h.malformed = null;
      form.selectUsage(ExpenseUsage.private);
      form.selectVisibility(ExpenseVisibility.private);
      form.replaceSplitMemberIds([]);
      for (final rate in ['', '-1', '0', 'NaN', '1.0000000000001']) {
        await expectLater(submit('개인', rate), throwsFormatException);
      }
      expect(h.writes, hasLength(2));
      expect(await submit('개인', '100'), ExpenseSave.confirmed);
      expect(h.writes.last.$1, 'save_private_expense');
      expect(h.writes.last.$2['p_original_amount_minor'], '1025');
      expect(h.writes.last.$2['p_expected_viewer_revision'], '42');
    },
  );

  group('lost-reply-and-exclusion: private recovery', () {
    late ExpenseFixture h;
    final provider = expenseFormViewModelProvider(
      ExpenseFormKey(tripId: journey, surface: 'standard'),
    );
    Future<ExpenseSave?> save({String note = '점심', ExpenseAccess? access}) => h
        .box
        .read(provider.notifier)
        .submit(
          access: access ?? h.access,
          title: '식사',
          amount: '10.25',
          rate: '1300.5',
          note: note,
        );
    Future<void> refresh({bool members = false}) async {
      await h.box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .refreshSections({
            ...expenseSection,
            if (members) WorkspaceSection.members,
          });
    }

    setUp(() async {
      h = ExpenseFixture();
      await h.open();
      h.box.listen(provider, (_, __) {});
      h.box.read(provider.notifier)
        ..initializeForCreate(
          currency: 'USD',
          expenseDate: '2026-12-20',
          paidBy: writer,
        )
        ..selectUsage(ExpenseUsage.private)
        ..selectVisibility(ExpenseVisibility.private);
    });

    test('stale refusal waits for explicit reconfirmation', () async {
      h.malformed = {};
      await expectLater(save(), throwsA(ExpenseWriteError.unknown));
      h.malformed = null;
      h.revision++;
      await refresh();
      final before = h.snapshots;
      await expectLater(save(), throwsA(ExpenseWriteError.stale));
      expect(h.snapshots, before + 1);
      expect(h.privateCreates, isEmpty);
      expect(h.writes, hasLength(2));
      expect(h.writes.last.$2, h.writes.first.$2);
      expect(await save(), ExpenseSave.confirmed);
      expect(h.writes, hasLength(3));
      expect(h.writes.last.$2['p_expected_revision'], '2');
      expect(
        h.writes.last.$2['p_request_id'],
        isNot(h.writes.first.$2['p_request_id']),
      );
    });

    test('changed memo is a new intent with current versions', () async {
      h.lose = true;
      await expectLater(save(), throwsA(ExpenseWriteError.unknown));
      await refresh();
      expect(await save(note: '저녁'), ExpenseSave.confirmed);
      expect(h.privateCreates, hasLength(2));
      expect(h.writes.last.$2['p_expected_viewer_revision'], '43');
      expect(h.writes.last.$2['p_memo']['memo'], '저녁');
    });

    test('only the unresolved form can retry across versions', () async {
      final oldAccess = h.access;
      final edit = oldAccess.change(mealId, 'edit', {'title': '수정'});
      expect(oldAccess.allows(edit), isTrue);
      h.lose = true;
      await expectLater(save(), throwsA(ExpenseWriteError.unknown));
      final old = h.box.read(provider).intent!;
      await refresh();
      final vm = h.box.read(expensesViewModelProvider(journey).notifier);
      await expectLater(
        vm.submit(h.access, edit),
        throwsA(ExpenseWriteError.denied),
      );
      await expectLater(
        vm.submit(h.access, old),
        throwsA(ExpenseWriteError.denied),
      );
      await expectLater(
        save(access: oldAccess),
        throwsA(ExpenseWriteError.denied),
      );
      h.account = debtor;
      h.box.invalidate(currentUserProvider);
      await expectLater(save(), throwsA(ExpenseWriteError.denied));
      h.account = null;
      h.box.invalidate(currentUserProvider);
      h.writerRole = 'viewer';
      await refresh(members: true);
      expect(h.access.editor, isFalse);
      await expectLater(save(), throwsA(ExpenseWriteError.denied));
      expect(h.writes, hasLength(1));
      h.writerRole = 'editor';
      await refresh(members: true);
      h.malformed = {};
      await expectLater(save(), throwsA(ExpenseWriteError.unknown));
      h.malformed = null;
      await refresh();
      expect(await save(), ExpenseSave.confirmed);
      expect(h.writes, hasLength(3));
      for (final write in h.writes) {
        expect(write.$2, old.params);
      }
    });

    test('A-B-A cannot inherit an unresolved create', () async {
      h.lose = true;
      await expectLater(save(), throwsA(ExpenseWriteError.unknown));
      final prior = h.access;
      final session = h.box.read(h.session.notifier);
      session.state = WorkspaceViewerIdentity(userId: debtor, generation: 2);
      await h.box.pump();
      session.state = WorkspaceViewerIdentity(userId: writer, generation: 3);
      await h.box.pump();
      expect(h.box.read(provider).intent, isNull);
      await expectLater(save(access: prior), throwsA(ExpenseWriteError.denied));
      expect(h.writes, hasLength(1));
    });
  });

  testWidgets('form-roundtrip: exact legacy review precedes allocation', (
    tester,
  ) async {
    final h =
        (await tester.runAsync(() async => ExpenseFixture()))!..legacy = true;
    await _mount(
      tester,
      h,
      AddExpenseScreen(tripId: journey, expenseId: mealId),
    );
    expect(find.text('10.25'), findsOneWidget);
    await _tap(tester, '나눈 금액 그대로 확정');
    expect(h.writes.single.$1, 'review_expense');
    expect(h.writes.single.$2['p_decision'], 'ledger');
    expect(h.writes.single.$2['p_data']['shares'], {debtor: '1025'});
    await _mount(
      tester,
      h,
      ExpenseDetailScreen(tripId: journey, expenseId: mealId),
    );
    expect(find.text('USD 10.25'), findsOneWidget);
    expect(
      h.access.read.byExpenseId[mealId]!.ledger!.originalAmountMinor,
      BigInt.from(1025),
    );
  });

  testWidgets('form-roundtrip: historical closure is not a direct receipt', (
    tester,
  ) async {
    final h =
        (await tester.runAsync(() async => ExpenseFixture(user: payer)))!
          ..ambiguous = true;
    await _mount(
      tester,
      h,
      ExpenseDetailScreen(tripId: journey, expenseId: mealId),
    );
    await _tap(tester, '기존 마감 유지');
    expect(find.text('직접 수납 확인'), findsNothing);
    expect(find.text('기존 마감 유지 · 직접 수납 아님'), findsOneWidget);
    await _tap(tester, '미수납으로 다시 열기');
    expect(h.writes.map((w) => w.$2['p_decision']), ['keep_closed', 'reopen']);
    expect(find.text('직접 수납 확인'), findsOneWidget);
  });

  test(
    'lost-reply-and-exclusion: invalid save and stale version; changed shares refresh stats once',
    () async {
      final h = ExpenseFixture();
      await h.open();
      h.box.listen(myPageStatsProvider, (_, next) {
        expect(next.errorMessage, isNull);
      });
      await pumpEventQueue();
      expect(h.stats, 1);
      final provider = expenseSplitViewModelProvider(
        ExpenseSplitKey(tripId: journey, expenseId: mealId),
      );
      h.box.listen(provider, (_, __) {});
      final vm = h.box.read(provider.notifier);
      final members = h.access.members.values.toList();
      final expense = h.access.read.byExpenseId[mealId]!.expense;
      vm.initialize(
        members: members,
        totalMinor: BigInt.from(1025),
        exponent: 0,
        shares: {debtor: BigInt.from(1025)},
      );
      vm.toggleMember(memberId: writer, expense: expense, members: members);
      vm.updateCustomAmount(writer, '25');
      await expectLater(
        vm.save(expense, h.access),
        throwsA(ExpenseWriteError.denied),
      );
      expect(h.writes, isEmpty);
      vm.updateCustomAmount(debtor, '1000');
      expect(await vm.save(expense, h.access), ExpenseSave.confirmed);
      await pumpEventQueue();
      expect(h.stats, 2);
      expect(h.writes.single.$2['p_data'], {
        'shares': {writer: '25', debtor: '1000'},
      });
      final prior = h.access;
      h.stale = true;
      await expectLater(
        _detail(h).deleteExpense(prior),
        throwsA(ExpenseWriteError.stale),
      );
      await pumpEventQueue();
      expect(prior.read.current, isFalse);
      expect(h.stats, 2);
      expect(h.writes, hasLength(2));
    },
  );

  testWidgets(
    'form-roundtrip: real draft dialog finalizes under the active subscription',
    (tester) async {
      final h =
          (await tester.runAsync(() async => ExpenseFixture()))!
            ..hasDraft = true;
      await h.open();
      await _mount(tester, h, TripCurrencyPanel(workspace: h.access.workspace));
      await _tap(tester, '환율 정하기');
      expect(
        h.box.read(globalCurrencyActionsProvider(journey)).draftToFinalize?.id,
        h.access.read.drafts.single.id,
      );
      await tester.enterText(find.byType(TextFormField), '100');
      expect(
        h.box.read(globalCurrencyActionsProvider(journey)).finalizeRateText,
        '100',
      );
      await _tap(tester, '확정');
      expect(
        h.writes,
        hasLength(1),
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(','),
      );
      expect(h.writes.single.$1, 'finalize_expense_currency_draft');
      expect(h.writes.single.$2['p_base_amount_minor'], '1025');
      expect(h.access.read.drafts, isEmpty);
      expect(find.text('환율 대기'), findsNothing);
    },
  );

  for (final warm in [false, true]) {
    testWidgets('form-roundtrip: USD 10.25 and memo, warm=$warm', (
      tester,
    ) async {
      final h =
          (await tester.runAsync(() async => ExpenseFixture(warm: warm)))!
            ..page = Completer<void>();
      final widget = AddExpenseScreen(tripId: journey, expenseId: mealId);
      await _mount(tester, h, widget, settle: false);
      expect(find.byType(TextField), findsNothing);
      h.page!.complete();
      await tester.pumpAndSettle();
      expect(find.text('10.25'), findsOneWidget);
      expect(find.text('여행 메모'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(1), '새 메모');
      await _tap(tester, '수정 완료');
      expect(h.writes.single.$2['p_command'], 'edit');
      expect(h.writes.single.$2['p_data'], {
        'memo': {'memo': '새 메모'},
      });
      expect(jsonDecode(h.memo)['other'], {'tag': 7});
      await _mount(tester, h, widget);
      expect(find.text('새 메모'), findsOneWidget);
      expect(find.text('10.25'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(2), '10.26');
      await _tap(tester, '수정 완료');
      final data = h.writes.last.$2['p_data'];
      expect(data['fx_kind'], 'reference');
      expect(data['provider'], 'bank');
      expect(data['original_amount_minor'], '1026');
    });
  }

  test('departed member: payer alone, failed read and exact replay', () async {
    final h = ExpenseFixture()..deleted = true;
    await h.open();
    final provider = expenseFormViewModelProvider(
      ExpenseFormKey(tripId: journey, surface: 'standard'),
    );
    h.box.listen(provider, (_, __) {});
    final form = h.box.read(provider.notifier)..initializeForCreate(
      currency: 'USD',
      expenseDate: '2026-12-20',
      paidBy: payer,
      splitMemberIds: [debtor],
    );
    Future<ExpenseSave?> submit() => form.submit(
      access: h.access,
      title: '점심',
      amount: '10.25',
      rate: '100',
      note: '메모',
    );
    final workspace = h.box.read(
      currentUserTripWorkspaceProvider(journey).notifier,
    );
    h.lose = true;
    await expectLater(submit(), throwsA(ExpenseWriteError.unknown));
    final original = h.box.read(provider).intent!;
    h.catalogUnavailable = true;
    h.payerDeparted = true;
    h.revision++;
    await workspace.refreshSections({
      ...expenseSection,
      WorkspaceSection.members,
    });
    expect(h.box.read(expenseAccessProvider(journey)), isNull);
    expect(h.box.read(provider).paidBy, payer);
    h.catalogUnavailable = false;
    await workspace.retryFailedReads();
    expect(h.access.members.containsKey(payer), isFalse);
    form.selectPayer(payer);
    form.toggleSplitMember(payer, true);
    expect(h.box.read(provider).paidBy, isNull);
    expect(h.box.read(provider).splitMemberIds, [debtor]);
    await expectLater(submit(), throwsFormatException);
    h.payerDeparted = false;
    h.revision++;
    await workspace.refreshSections({
      ...expenseSection,
      WorkspaceSection.members,
    });
    expect(h.access.members.containsKey(payer), isTrue);
    expect(h.box.read(provider).paidBy, isNull);
    expect(h.box.read(provider).splitMemberIds, [debtor]);
    await expectLater(submit(), throwsFormatException);
    expect(h.writes, hasLength(1));
    form.selectPayer(payer);
    expect(await submit(), ExpenseSave.confirmed);
    expect(h.box.read(provider).intent, same(original));
    expect(h.writes, hasLength(2));
    expect(h.writes.last.$2, h.writes.first.$2);
    expect(h.inserted, hasLength(1));
  });

  for (final sheet in [false, true]) {
    for (final paying in [false, true]) {
      for (final timing in ['before', 'unknown', 'pending']) {
        testWidgets(
          'departed member: sheet=$sheet paying=$paying $timing',
          (tester) => _departure(tester, sheet, paying, timing),
        );
      }
    }

    testWidgets(
      'lost-reply-and-exclusion: private retry after refresh sheet=$sheet',
      (tester) async {
        final h = (await tester.runAsync(() async => ExpenseFixture()))!;
        await h.open();
        await _mount(
          tester,
          h,
          sheet
              ? AddExpenseBottomSheet(
                schedule: schedule,
                workspace: h.access.workspace,
              )
              : AddExpenseScreen(tripId: journey),
        );
        final fields = find.byType(TextField);
        if (!sheet) await tester.enterText(fields.first, '점심');
        await tester.enterText(fields.at(sheet ? 1 : 2), '10.25');
        await tester.enterText(fields.at(sheet ? 2 : 3), '1300.5');
        await tester.enterText(fields.at(sheet ? 3 : 1), '메모');
        final selector =
            sheet
                ? find.byType(Switch)
                : find.byKey(const ValueKey('expense-type-private'));
        await tester.ensureVisible(selector);
        await tester.tap(selector);
        await tester.pumpAndSettle();
        await _tap(tester, '나만 보기');
        final submit = sheet ? '경비 등록' : '등록 완료';
        final before = h.snapshots;
        h.lose = true;
        h.hold = Completer<void>();
        await tester.ensureVisible(find.text(submit));
        await tester.pumpAndSettle();
        await tester.tap(find.text(submit));
        await tester.tap(find.text(submit));
        await tester.pump();
        expect(h.writes.single.$1, 'save_private_expense');
        h.hold!.complete();
        await tester.pumpAndSettle();
        expect(find.text(ExpenseWriteError.unknown.message), findsOneWidget);
        expect(h.snapshots, before);
        final first = h.writes.single.$2;
        expect(first['p_schedule_id'], sheet ? schedule.id : null);
        expect(first['p_expected_viewer_revision'], '42');
        if (sheet) h.revision++;
        await h.box
            .read(currentUserTripWorkspaceProvider(journey).notifier)
            .refreshSections(expenseSection);
        await tester.pumpAndSettle();
        expect(h.access.read.snapshot.viewerRevision, BigInt.from(43));
        expect(h.snapshots, before + 1);
        await _tap(tester, submit);
        expect(h.writes, hasLength(2));
        expect(h.privateCreates, hasLength(1));
        expect(h.writes.last.$2, first);
        expect(h.snapshots, before + 2);
        expect(find.text('목록'), findsOneWidget);
        expect(find.text('경비를 확정했어요.'), findsOneWidget);
      },
    );

    testWidgets(
      'lost-reply-and-exclusion: catalog failure, retry, private validation sheet=$sheet',
      (tester) async {
        final h = (await tester.runAsync(() async => ExpenseFixture()))!;
        await h.open();
        final workspace = h.access.workspace;
        h.catalogUnavailable = true;
        await h.box
            .read(currentUserTripWorkspaceProvider(journey).notifier)
            .refreshSections(expenseSection);
        await _mount(
          tester,
          h,
          sheet
              ? AddExpenseBottomSheet(schedule: schedule, workspace: workspace)
              : AddExpenseScreen(tripId: journey),
        );
        expect(find.byType(TextField), findsNothing);
        expect(h.writes, isEmpty);
        await _capture(tester, 'catalog-failure-$sheet');
        h.catalogUnavailable = false;
        await _tap(tester, '경비를 불러오지 못했어요. 다시 시도');
        final fields = find.byType(TextField);
        if (!sheet) await tester.enterText(fields.first, '개인');
        await tester.enterText(fields.at(sheet ? 1 : 2), '10.25');
        final selector =
            sheet
                ? find.byType(Switch)
                : find.byKey(const ValueKey('expense-type-private'));
        await tester.ensureVisible(selector);
        await tester.tap(selector);
        await tester.pumpAndSettle();
        await _tap(tester, '나만 보기');
        final submit = sheet ? '경비 등록' : '등록 완료';
        await _tap(tester, submit);
        expect(h.writes, isEmpty);
        expect(find.text('이 경비에는 양수 환율이 필요해요.'), findsOneWidget);
        await tester.enterText(fields.at(sheet ? 2 : 3), '100');
        await _tap(tester, submit);
        expect(h.writes.single.$1, 'save_private_expense');
        expect(h.writes.single.$2['p_original_amount_minor'], '1025');
        expect(h.writes.single.$2['p_schedule_id'], sheet ? schedule.id : null);
      },
    );

    testWidgets('form-roundtrip: draft surface sheet=$sheet', (tester) async {
      final h = (await tester.runAsync(() async => ExpenseFixture()))!;
      await h.open();
      await _mount(
        tester,
        h,
        sheet
            ? AddExpenseBottomSheet(
              schedule: schedule,
              workspace: h.access.workspace,
            )
            : AddExpenseScreen(tripId: journey),
      );
      final fields = find.byType(TextField);
      if (!sheet) await tester.enterText(fields.first, '점심');
      await tester.enterText(fields.at(sheet ? 1 : 2), '10.25');
      await tester.enterText(fields.at(sheet ? 3 : 1), '식사 메모');
      await _tap(tester, sheet ? '경비 등록' : '등록 완료');
      expect(h.writes.single.$1, 'save_expense_currency_draft');
      final args = h.writes.single.$2;
      expect(args['p_original_amount_minor'], '1025');
      expect(args['p_schedule_id'], sheet ? schedule.id : null);
      expect(jsonDecode(args['p_memo'])['memo'], '식사 메모');
    });
  }

  for (final path in ['form', 'sheet', 'receipt', 'split']) {
    testWidgets('저장 후 재조회: 두 번 거절 후 복구 ($path)', (tester) async {
      final h =
          (await tester.runAsync(
            () async =>
                ExpenseFixture(user: path == 'receipt' ? payer : writer),
          ))!;
      await h.open();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _mount(
        tester,
        h,
        switch (path) {
          'form' => AddExpenseScreen(tripId: journey),
          'sheet' => AddExpenseBottomSheet(
            schedule: schedule,
            workspace: h.access.workspace,
          ),
          _ => ExpenseDetailScreen(tripId: journey, expenseId: mealId),
        },
        height: 844,
        home: CustomScrollView(
          controller: controller,
          slivers: [
            WorkspaceSliverHeader(
              workspace: h.access.workspace,
              dDayText: 'D-1',
              selectedIndex: 2,
              onTabSelected: (_) {},
            ),
          ],
        ),
      );
      if (path == 'split') {
        await _tap(tester, '기준 통화 분담 변경');
        await _tap(tester, '공평한 1/N');
        final member = find.byType(Checkbox).first;
        await tester.ensureVisible(member);
        await tester.tap(member);
        await tester.pumpAndSettle();
      }
      if (path == 'form' || path == 'sheet') {
        final fields = find.byType(TextField);
        if (path == 'form') await tester.enterText(fields.first, '점심');
        await tester.enterText(fields.at(path == 'form' ? 2 : 1), '10.25');
      }
      final reads = h.snapshots;
      h.offline = true;
      await _tap(tester, switch (path) {
        'form' => '등록 완료',
        'sheet' => '경비 등록',
        'receipt' => '직접 수납 확인',
        _ => '설정 변경 저장',
      });
      await _capture(tester, 'saved-$path');
      expect((h.writes.length, h.snapshots - reads), (1, 1));
      const retry = '저장 완료 · 새로고침';
      expect(find.text(retry).hitTestable(), findsOneWidget);
      await _tap(tester, '다시 불러오기');
      await _capture(tester, 'refused-$path');
      expect(find.text('다시 불러오기').hitTestable(), findsOneWidget);
      expect((h.writes.length, h.snapshots - reads), (1, 2));
      if (path == 'sheet') {
        ScaffoldMessenger.of(
          tester.element(find.text(retry)),
        ).showSnackBar(const SnackBar(content: Text('다른 작업 안내')));
      }
      h.offline = false;
      await _tap(tester, path == 'form' ? '다시 불러오기' : retry);
      await _capture(tester, 'recovered-$path');
      expect((h.writes.length, h.snapshots - reads), (1, 3));
      expect(find.textContaining('저장 완료'), findsNothing);
      expect(find.text('다시 불러오기'), findsNothing);
      if (path == 'sheet') {
        expect(find.text('다른 작업 안내'), findsOneWidget);
      }
      if (path == 'form' || path == 'sheet') {
        expect(find.byType(WorkspaceSliverHeader), findsOneWidget);
      } else if (path == 'receipt') {
        expect(find.text('수납 취소'), findsOneWidget);
      }
    });
  }

  for (final dark in [false, true]) {
    testWidgets('지출 상세와 삭제 확인의 단추 대비와 취소 · dark=$dark', (tester) async {
      final h = (await tester.runAsync(() async => ExpenseFixture()))!;
      h.legacy = true;
      await h.open();
      await _mount(
        tester,
        h,
        ExpenseDetailScreen(tripId: journey, expenseId: mealId),
        dark: dark,
      );

      void checkAction(Finder scope, String label, Color background) {
        final text = find.descendant(of: scope, matching: find.text(label));
        final glyphs = find.descendant(
          of: text,
          matching: find.byType(RichText),
        );
        final ink = tester.widget<RichText>(glyphs).text.style!.color!;
        final a = ink.computeLuminance() + .05;
        final b = background.computeLuminance() + .05;
        expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5), reason: label);
      }

      final detail = find.byType(ExpenseDetailScreen);
      final page = find.descendant(of: detail, matching: find.byType(Scaffold));
      final background = tester.widget<Scaffold>(page).backgroundColor!;
      for (final label in ['수정', '삭제', '정산 인원/금액 세부 편집']) {
        checkAction(detail, label, background);
      }
      await _tap(tester, '삭제');
      final dialog = find.byType(AlertDialog);
      final theme = Theme.of(tester.element(dialog));
      for (final label in ['삭제', '취소']) {
        checkAction(dialog, label, theme.dialogTheme.backgroundColor!);
      }
      await _tap(tester, '취소');
      expect(dialog, findsNothing);
      expect(detail, findsOneWidget);
      expect(h.writes, isEmpty);
    });
  }

  testWidgets('저장 후 재조회: 응답 대기 중 같은 버튼을 눌러도 한 번만 읽는다', (tester) async {
    final h = (await tester.runAsync(() async => ExpenseFixture(user: payer)))!;
    await _mount(
      tester,
      h,
      ExpenseDetailScreen(tripId: journey, expenseId: mealId),
    );
    h.offline = true;
    await _tap(tester, '직접 수납 확인');
    final reads = h.snapshots;
    h.offline = false;
    final delayed = h.page = Completer<void>();
    final button = find.text('저장 완료 · 새로고침');
    final point = tester.getCenter(button);
    await tester.tapAt(point);
    await tester.pump();
    await tester.tapAt(point);
    await tester.pump();
    delayed.complete();
    await tester.pumpAndSettle();
    expect((h.writes.length, h.snapshots - reads), (1, 1));
    expect(find.text('수납 취소'), findsOneWidget);
  });

  testWidgets('lost-reply-and-exclusion: post-save retry only reads', (
    tester,
  ) async {
    final h = (await tester.runAsync(() async => ExpenseFixture(user: payer)))!;
    await _mount(
      tester,
      h,
      ExpenseDetailScreen(tripId: journey, expenseId: mealId),
    );
    h.offline = true;
    await _tap(tester, '직접 수납 확인');
    expect(
      h.box.read(workspaceReadStatusProvider(journey)).savedButRefreshFailed,
      isTrue,
    );
    h.offline = false;
    await _tap(tester, '저장 완료 · 새로고침');
    expect(h.writes, hasLength(1));
    expect(find.text('수납 취소'), findsOneWidget);
  });

  test(
    'lost-reply-and-exclusion: review and A-B-A reject stale receipt publication',
    () async {
      final h = ExpenseFixture(user: payer)..review = true;
      await h.open();
      await expectLater(
        _detail(h).toggleSettlement(h.access, debtor, true),
        throwsA(ExpenseWriteError.denied),
      );
      expect(h.writes, isEmpty);
      h.review = false;
      await h.box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .refreshSections(expenseSection);
      h.hold = Completer<void>();
      final write = _detail(h).toggleSettlement(h.access, debtor, true);
      await h.started.future.timeout(const Duration(seconds: 2));
      final viewer = h.box.read(h.session.notifier);
      viewer.state = WorkspaceViewerIdentity(userId: debtor, generation: 2);
      await h.box.pump();
      viewer.state = WorkspaceViewerIdentity(userId: payer, generation: 3);
      await h.box.pump();
      await pumpEventQueue();
      final before = h.snapshots;
      h.hold!.complete();
      await expectLater(write, throwsA(ExpenseWriteError.denied));
      await pumpEventQueue();
      expect(h.snapshots, before);
    },
  );

  for (final width in [320, 768]) {
    for (final dark in [false, true]) {
      testWidgets('form-roundtrip: Korean surfaces $width dark=$dark', (
        tester,
      ) async {
        final h = (await tester.runAsync(() async => ExpenseFixture()))!;
        await h.open();
        final tag = '$width-${dark ? "dark" : "light"}';
        for (final entry
            in {
              'edit': AddExpenseScreen(tripId: journey, expenseId: mealId),
              'sheet': AddExpenseBottomSheet(
                schedule: schedule,
                workspace: h.access.workspace,
              ),
              'split': ExpenseDetailScreen(tripId: journey, expenseId: mealId),
            }.entries) {
          await _mount(
            tester,
            h,
            entry.value,
            width: width.toDouble(),
            dark: dark,
          );
          if (entry.key == 'edit') {
            await tester.ensureVisible(find.text('10.25'));
          }
          if (entry.key == 'split') {
            await _tap(tester, '기준 통화 분담 변경');
            await tester.ensureVisible(find.text('설정 변경 저장'));
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _capture(tester, '${entry.key}-$tag');
        }
      });
    }
  }
}

Future<void> _departure(
  WidgetTester tester,
  bool sheet,
  bool paying,
  String timing,
) async {
  final h =
      (await tester.runAsync(() async => ExpenseFixture()))!..deleted = true;
  await h.open();
  final provider = expenseFormViewModelProvider(
    ExpenseFormKey(
      tripId: journey,
      surface: sheet ? 'schedule' : 'standard',
      scheduleId: sheet ? schedule.id : null,
    ),
  );
  ExpenseFormState form() => h.box.read(provider);
  await _mount(
    tester,
    h,
    sheet
        ? AddExpenseBottomSheet(
          schedule: schedule,
          workspace: h.access.workspace,
        )
        : AddExpenseScreen(tripId: journey),
    height: 844,
  );
  final fields = find.byType(TextField);
  await tester.enterText(fields.first, '저녁');
  await tester.enterText(fields.at(sheet ? 1 : 2), '10.25');
  await tester.enterText(fields.at(sheet ? 2 : 3), '1300.5');
  await tester.enterText(fields.at(sheet ? 3 : 1), '식사 메모');
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final dropdown = find.byWidgetPredicate(
    (w) =>
        w is DropdownButton<String> &&
        w.items!.any((item) => item.value == writer),
  );
  Future<void> press(Finder target) async {
    await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
  }

  Future<void> choose(String name) async {
    await press(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).hitTestable().last);
    await tester.pumpAndSettle();
  }

  if (paying) await choose('결제자');
  expect(form().paidBy, paying ? payer : writer);
  expect(form().splitMemberIds, unorderedEquals([writer, payer, debtor]));
  final submit = find.text(sheet ? '경비 등록' : '등록 완료');
  final sent = timing != 'before';
  if (sent) {
    h.lose = true;
    if (timing == 'pending') h.hold = Completer<void>();
    await press(submit);
    await tester.pump();
    expect(h.writes.single.$1, 'create_expense_v2');
    if (timing == 'unknown') {
      await tester.pumpAndSettle();
      expect(find.text(ExpenseWriteError.unknown.message), findsOneWidget);
    }
  }
  h.payerDeparted = true;
  h.revision++;
  await h.box
      .read(currentUserTripWorkspaceProvider(journey).notifier)
      .refreshSections({...expenseSection, WorkspaceSection.members});
  expect(h.access.members.keys, unorderedEquals([writer, debtor]));
  await tester.pump();
  expect(tester.takeException(), isNull);
  expect(form().splitMemberIds, unorderedEquals([writer, debtor]));
  expect(form().paidBy, paying ? isNull : writer);
  if (timing == 'pending') {
    expect(form().isSaving, isTrue);
    h.hold!.complete();
  }
  await tester.pumpAndSettle();
  expect(find.textContaining('여행을 떠나'), findsWidgets);
  expect(find.text('경비를 확정했어요.'), findsNothing);
  if (paying) {
    expect(tester.widget<DropdownButton<String>>(dropdown).value, isNull);
    if (timing == 'unknown') {
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      await _capture(tester, 'payer-$sheet');
    }
    await choose('동행인');
    expect(form().paidBy, debtor);
  }
  await press(submit);
  await tester.pumpAndSettle();
  expect(h.writes, hasLength(sent ? 1 : 0));
  if (timing == 'unknown') await _capture(tester, 'notice-$sheet-$paying');
  final chip = find.widgetWithText(FilterChip, '동행인');
  await press(chip);
  await tester.pumpAndSettle();
  expect(form().splitMemberIds, [writer]);
  if (sent) {
    expect(find.textContaining('이전 저장'), findsOneWidget);
    expect(form().intent!.params, h.writes.single.$2);
  }
  expect(h.writes, hasLength(sent ? 1 : 0));
  await press(submit);
  await tester.pumpAndSettle();
  expect(h.writes, hasLength(sent ? 2 : 1));
  final args = h.writes.last.$2;
  expect(args['p_paid_by'], paying ? debtor : writer);
  expect(args['p_participant_ids'], [writer]);
  expect(args['p_schedule_id'], sheet ? schedule.id : null);
  expect(args['p_original_amount_minor'], '1025');
  expect(args['p_fx_to_base'], '1300.5');
  expect(args['p_title'], '저녁');
  expect(jsonDecode(args['p_memo'])['memo'], '식사 메모');
  expect(h.inserted, hasLength(sent ? 2 : 1));
  expect(find.text('목록'), findsOneWidget);
  expect(find.text('경비를 확정했어요.'), findsOneWidget);
}

ExpenseDetailViewModel _detail(ExpenseFixture h) {
  final p = expenseDetailViewModelProvider(
    ExpenseDetailKey(tripId: journey, expenseId: mealId),
  );
  h.box.listen(p, (_, __) {});
  return h.box.read(p.notifier);
}

Future<void> _mount(
  WidgetTester tester,
  ExpenseFixture h,
  Widget child, {
  Widget home = const Text('목록'),
  bool settle = true,
  double width = 390,
  double? height,
  bool dark = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height ?? (width < 400 ? 700 : 1024));
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          key: UniqueKey(),
          theme: dark ? darkTheme : lightTheme,
          home: Scaffold(body: home),
        ),
      ),
    ),
  );
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: child)));
  await tester.pump();
  if (settle) await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final finder = find.text(label);
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  const dir = String.fromEnvironment('EXPENSE_UI_DIR');
  if (dir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(dir).create(recursive: true);
    await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}
