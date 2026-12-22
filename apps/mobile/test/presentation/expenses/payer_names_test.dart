import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_member_labels.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import '../../core/util/settlement_wire_test.dart' show id;
import 'expense_mutation_fixture.dart';
import 'payer_names_fixture.dart';

final _field = find.byType(DropdownButton<String>);
Finder _chip(String label) => find.widgetWithText(FilterChip, label);
Finder _option(String label) =>
    find
        .descendant(
          of: find.byType(DropdownMenuItem<String>),
          matching: find.text(label),
        )
        .hitTestable();

Future<void> _refresh(WidgetTester t, NamedTrip h) async {
  h.revision++;
  await h.box
      .read(currentUserTripWorkspaceProvider(journey).notifier)
      .refreshSections({...expenseSection, WorkspaceSection.members});
  await t.pumpAndSettle();
}

void _noIds() {
  for (final value in [writer, debtor, payer]) {
    expect(find.textContaining(value), findsNothing);
    expect(find.bySemanticsLabel(RegExp(value)), findsNothing);
  }
}

void main() {
  setUpAll(loadNameFonts);

  test('reserved originals, empty names and gaps survive reordering', () async {
    final h = NamedTrip();
    await h.open();
    final raw = [
      '동행인',
      '\t동행인\u00a0',
      '동행인 (1)',
      '동행인 (3) ',
      '이름 없는 동행인',
      '이름 없는 동행인 (1)',
      '\t\u00a0\u3000',
      '',
      '동행인 (2)',
    ];
    final members = [
      for (final (i, name) in raw.indexed)
        TripMember(
          id: id(i + 1),
          name: name,
          role: 'viewer',
          status: i == 8 ? 'pending' : 'accepted',
        ),
    ];
    for (final order in [members, members.reversed.toList()]) {
      final labels = SettlementMemberLabels.of(
        h.access.workspace.copyWith(members: order),
      );
      expect(
        [for (var i = 1; i <= 8; i++) labels.label(id(i))],
        [
          '동행인 (2)',
          '동행인 (4)',
          '동행인 (1)',
          '동행인 (3)',
          '이름 없는 동행인',
          '이름 없는 동행인 (1)',
          '이름 없는 동행인 (2)',
          '이름 없는 동행인 (3)',
        ],
      );
      expect(labels.contains(id(9)), isFalse);
    }
  });

  testWidgets('receipt reserves an existing numbered name', (t) async {
    final h = (await t.runAsync(() async => NumberedReceipt()))!;
    await mountNames(t, h);
    await press(t, find.text('묶음 정산 · 수령 내역'));
    await press(t, find.text('내 수령 확인'));
    await captureNames(t, 'receipt');
    _noIds();
    expect(h.writes, isEmpty);
    expect(find.textContaining('동행인 (1) → 동행인 (1)'), findsNothing);
    expect(find.textContaining('동행인 (2) → 동행인 (1) · KRW 1025'), findsOneWidget);
    await press(t, find.text('확인하고 기록'));
    expect(h.writes.single.$1, 'confirm_settlement_transfer');
    expect(h.writes.single.$2['p_transfer_id'], id(74));
    expect(h.applied, hasLength(1));
  });

  for (final sheet in [false, true]) {
    testWidgets('twins have distinct payer and share labels sheet=$sheet', (
      t,
    ) async {
      final h = (await t.runAsync(() async => NamedTrip()))!;
      await mountNames(t, h);
      await openForm(t, h, sheet);
      await press(t, _field);
      await captureNames(t, 'menu-$sheet');
      final items = t.widget<DropdownButton<String>>(_field).items!;
      expect(
        items.map((item) => item.value),
        unorderedEquals([writer, payer, debtor]),
      );
      final labels = t.widgetList<Text>(
        find
            .descendant(
              of: find.byType(DropdownMenuItem<String>),
              matching: find.byType(Text),
            )
            .hitTestable(),
      );
      expect(labels.map((text) => text.data).toSet(), hasLength(3));
      final chosen = sheet ? '동행인 (2)' : '동행인 (1)';
      final other = sheet ? '동행인 (1)' : '동행인 (2)';
      await t.tap(_option(chosen));
      await t.pumpAndSettle();
      expect(
        t.widget<DropdownButton<String>>(_field).value,
        sheet ? debtor : payer,
      );
      expect(_chip(other), findsOneWidget);
      await press(t, _chip(chosen));
      await press(t, _chip('작성자'));
      expect(t.widget<FilterChip>(_chip(other)).selected, isTrue);
      expect(h.writes, isEmpty);
      await captureNames(t, 'chips-$sheet');
      await press(t, find.text(sheet ? '경비 등록' : '등록 완료'));
      final (op, body) = h.writes.single;
      expect(op, 'create_expense_v2');
      expect(body['p_paid_by'], sheet ? debtor : payer);
      expect(body['p_participant_ids'], [sheet ? payer : debtor]);
      expect(body['p_participant_amounts_minor'], ['13330']);
      expect(find.text('경비를 확정했습니다.'), findsOneWidget);
    });

    testWidgets('stale numbered option cannot retarget sheet=$sheet', (
      t,
    ) async {
      final h = (await t.runAsync(() async => NamedTrip()))!;
      h.names[writer] = '동행인 (1)';
      h.names[payer] = ' 동행인 ';
      await mountNames(t, h);
      await openForm(t, h, sheet);
      await press(t, _field);
      h.payerDeparted = true;
      await _refresh(t, h);
      expect(h.access.members.keys, unorderedEquals([writer, debtor]));
      await t.tap(_option('동행인 (2)'));
      await t.pumpAndSettle();
      expect(t.widget<DropdownButton<String>>(_field).value, writer);
      expect(_chip('동행인'), findsOneWidget);
      expect(_chip('동행인 (2)'), findsNothing);
      h.payerDeparted = false;
      h.reverse = true;
      await _refresh(t, h);
      expect(t.widget<FilterChip>(_chip('동행인 (2)')).selected, isFalse);
      await press(t, _field);
      await t.tap(_option('동행인 (3)'));
      await t.pumpAndSettle();
      expect(t.widget<DropdownButton<String>>(_field).value, debtor);
      await press(t, _chip('동행인 (2)'));
      await press(t, _chip('동행인 (3)'));
      await press(t, _chip('동행인 (1)'));
      expect(h.writes, isEmpty);
      await press(t, find.text(sheet ? '경비 등록' : '등록 완료'));
      expect(h.writes.single.$2['p_paid_by'], debtor);
      expect(h.writes.single.$2['p_participant_ids'], [payer]);
    });

    testWidgets('blank fallback stays accessible at 320dp sheet=$sheet', (
      t,
    ) async {
      final h = (await t.runAsync(() async => NamedTrip()))!;
      const real = '이름 없는 동행인';
      const numbered = '$real (1)';
      const generated = '$real (2)';
      h.names.addAll({writer: numbered, payer: '\t\u00a0\u3000', debtor: real});
      await mountNames(t, h, narrow: true);
      await openForm(t, h, sheet);
      await press(t, _field);
      expect(h.access.members[payer]!.name, '\t\u00a0\u3000');
      for (final label in [real, numbered, generated]) {
        expect(t.getSemantics(_option(label)).label, contains(label));
        final text = t.renderObject<RenderParagraph>(_option(label));
        expect(text.didExceedMaxLines, isFalse);
      }
      _noIds();
      await captureNames(t, 'narrow-menu-$sheet');
      await t.tap(_option(generated));
      await t.pumpAndSettle();
      expect(t.widget<DropdownButton<String>>(_field).value, payer);
      expect(t.getSemantics(_field).label, contains(generated));
      expect(
        find.descendant(of: _field, matching: find.byTooltip(generated)),
        findsOneWidget,
      );
      await captureNames(t, 'narrow-selection-$sheet');
      await press(t, _chip(generated));
      expect(t.getSemantics(_chip(generated)).label, contains(generated));
      expect(t.widget<FilterChip>(_chip(real)).selected, isTrue);
      _noIds();
      h.writerRole = 'viewer';
      await _refresh(t, h);
      expect(t.widget<DropdownButton<String>>(_field).onChanged, isNull);
      expect(t.widget<FilterChip>(_chip(generated)).onSelected, isNull);
      expect(find.textContaining('읽기 전용'), findsOneWidget);
      expect(find.text(sheet ? '경비 등록' : '등록 완료'), findsNothing);
      expect(h.writes, isEmpty);
    });
  }
}
