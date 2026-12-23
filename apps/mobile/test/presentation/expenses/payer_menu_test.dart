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
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_state.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_form_viewmodel.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';

enum _Menu { closed, open, rejoin, pending }

const _memo = '문자 그대로 { "ignore": true }';
const _captureKey = ValueKey('payer-capture');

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

  for (final sheet in [false, true]) {
    for (final paying in [false, true]) {
      for (final menu in _Menu.values) {
        for (final lost in [false, true]) {
          final scenario = '${menu.name} sheet=$sheet Bpays=$paying lost=$lost';
          testWidgets(
            '$scenario: only a fresh choice restores submission after departure',
            (tester) async {
              final h = await _open(tester, sheet, dark: menu == _Menu.rejoin);
              final provider = expenseFormViewModelProvider(
                ExpenseFormKey(
                  tripId: journey,
                  surface: sheet ? 'schedule' : 'standard',
                  scheduleId: sheet ? schedule.id : null,
                ),
              );
              ExpenseFormState form() => h.box.read(provider);
              final dropdown = find.byType(DropdownButton<String>);
              DropdownButton<String> button() => tester.widget(dropdown);
              final submit = find.text(sheet ? '경비 등록' : '등록 완료');
              Finder chip(String name) => find.widgetWithText(FilterChip, name);
              Future<void> tap(Finder target) async {
                await Scrollable.ensureVisible(
                  tester.element(target),
                  alignment: 0.5,
                );
                await tester.pumpAndSettle();
                expect(target.hitTestable(), findsOneWidget);
                await tester.tap(target);
                await tester.pumpAndSettle();
              }

              Future<void> choose(String label, String id) async {
                final option =
                    find
                        .descendant(
                          of: find.byType(DropdownMenuItem<String>),
                          matching: find.text(label),
                        )
                        .hitTestable();
                expect(option, findsOneWidget);
                final item = find.ancestor(
                  of: option,
                  matching: find.byType(DropdownMenuItem<String>),
                );
                expect(tester.widget<DropdownMenuItem<String>>(item).value, id);
                await tester.tap(option);
                await tester.pumpAndSettle();
              }

              await tap(dropdown);
              await choose(paying ? '결제자' : '동행인', paying ? payer : debtor);
              await tap(chip('작성자'));
              await tap(chip(paying ? '결제자' : '동행인'));
              expect(form().paidBy, paying ? payer : debtor);
              expect(form().splitMemberIds, [paying ? debtor : payer]);
              final oldChip = tester.widget<FilterChip>(chip('결제자'));
              final oldSave = tester.widget<FilledButton>(
                find.widgetWithText(FilledButton, sheet ? '경비 등록' : '등록 완료'),
              );
              if (lost) {
                h.lose = true;
                await tap(submit);
                expect(h.writes.single.$1, 'create_expense_v2');
                expect(
                  find.text(ExpenseWriteError.unknown.message),
                  findsOneWidget,
                );
              }
              final original = form().intent;
              final before = jsonEncode(h.writes.map((w) => w.$2).toList());
              final rejoin = menu == _Menu.rejoin;
              if (rejoin) {
                await tester.showKeyboard(find.byType(TextField).first);
                expect(tester.testTextInput.isVisible, isTrue);
                tester.view.viewInsets = const FakeViewPadding(bottom: 290);
                await tester.pumpAndSettle();
              }
              if (menu != _Menu.closed) await tap(dropdown);
              if (menu == _Menu.pending) h.page = Completer<void>();
              await _refresh(tester, h, departed: true);
              expect(tester.takeException(), isNull);
              expect(
                button().items!.map((m) => m.value),
                unorderedEquals([writer, debtor]),
              );
              expect(chip('결제자'), findsNothing);
              expect(form().paidBy, paying ? isNull : debtor);
              expect(form().splitMemberIds, paying ? [debtor] : isEmpty);
              if (rejoin) {
                await _refresh(tester, h, departed: false);
                expect(
                  tester.widget<FilterChip>(chip('결제자')).selected,
                  isFalse,
                );
              }
              final name = '${sheet ? "sheet" : "screen"}-${menu.name}';
              if (menu != _Menu.closed) {
                if (paying && lost) await _capture(tester, '$name-menu');
                await choose('결제자', payer);
                expect(tester.takeException(), isNull);
              }
              expect(button().value, paying ? isNull : debtor);
              expect(form().paidBy, paying ? isNull : debtor);
              expect(form().splitMemberIds, paying ? [debtor] : isEmpty);
              expect(find.textContaining('여행을 떠나'), findsOneWidget);
              if (paying && lost) await _capture(tester, '$name-after');
              FocusManager.instance.primaryFocus?.unfocus();
              tester.view.resetViewInsets();
              await tester.pumpAndSettle();
              if (rejoin) {
                h.writerRole = 'viewer';
                await _refresh(tester, h, departed: false);
                expect(find.textContaining('읽기 전용'), findsOneWidget);
                expect(h.access.editor, isFalse);
                expect(submit, findsNothing);
                h.writerRole = 'editor';
                await _refresh(tester, h, departed: false);
                expect(h.access.editor, isTrue);
              }
              await tap(submit);
              if (!rejoin) oldChip.onSelected!(true);
              if (lost) expect(find.textContaining('이전 저장'), findsOneWidget);
              oldSave.onPressed!();
              await tester.pumpAndSettle();
              expect(
                find.text(ExpenseWriteError.denied.message),
                findsOneWidget,
              );
              expect(form().intent, same(original));
              expect(jsonEncode(h.writes.map((w) => w.$2).toList()), before);
              if (lost) {
                expect(original!.params, h.writes.single.$2);
              }
              expect(find.text('경비를 확정했습니다.'), findsNothing);
              await tap(dropdown);
              if (sheet) {
                expect(
                  tester.getSize(dropdown).height,
                  greaterThanOrEqualTo(kMinInteractiveDimension),
                );
              }
              await tester.tapAt(const Offset(4, 4));
              await tester.pumpAndSettle();
              expect(button().value, paying ? isNull : debtor);
              expect(form().memberNotice, isNotNull);
              if (paying) {
                if (sheet) {
                  await tester.tapAt(
                    tester.getTopLeft(dropdown) + const Offset(8, 8),
                  );
                  await tester.pumpAndSettle();
                } else {
                  await tap(dropdown);
                }
                await choose('작성자', writer);
              } else {
                await tap(chip('작성자'));
              }
              expect(form().memberNotice, isNull);
              if (lost) expect(find.textContaining('이전 저장'), findsOneWidget);
              expect(h.writes, hasLength(lost ? 1 : 0));
              final values = tester.widgetList<TextField>(
                find.byType(TextField),
              );
              expect(
                values.map((field) => field.controller!.text),
                unorderedEquals(['교통', '10.25', '1300.5', _memo]),
              );
              await tap(submit);
              expect(h.writes, hasLength(lost ? 2 : 1));
              expect(h.inserted, hasLength(lost ? 2 : 1));
              final (op, args) = h.writes.last;
              expect(op, 'create_expense_v2');
              expect(args['p_trip_id'], journey);
              expect(args['p_schedule_id'], sheet ? schedule.id : null);
              expect(args['p_expense_date'], '2026-12-20');
              expect(args['p_title'], '교통');
              expect(jsonDecode(args['p_memo'])['memo'], _memo);
              expect(args['p_usage_type'], 'shared');
              expect(args['p_original_currency'], 'USD');
              expect(args['p_original_amount_minor'], '1025');
              expect(args['p_fx_to_base'], '1300.5');
              expect(args['p_base_amount_minor'], '13330');
              expect(args['p_paid_by'], paying ? writer : debtor);
              expect(args['p_participant_ids'], [paying ? debtor : writer]);
              expect(args['p_participant_amounts_minor'], ['13330']);
              expect(find.text('목록'), findsOneWidget);
              expect(find.text('경비를 확정했습니다.'), findsOneWidget);
            },
          );
        }
      }
    }
  }
}

Future<void> _refresh(
  WidgetTester tester,
  ExpenseFixture h, {
  required bool departed,
}) async {
  h.payerDeparted = departed;
  h.revision++;
  final refresh = h.box
      .read(currentUserTripWorkspaceProvider(journey).notifier)
      .refreshSections({...expenseSection, WorkspaceSection.members});
  if (h.page case final page?) {
    await tester.pump();
    expect(h.box.read(expenseAccessProvider(journey)), isNull);
    page.complete();
    h.page = null;
  }
  await refresh;
  expect(
    h.access.members.keys,
    unorderedEquals([writer, if (!departed) payer, debtor]),
  );
  await tester.pumpAndSettle();
}

Future<ExpenseFixture> _open(
  WidgetTester tester,
  bool sheet, {
  required bool dark,
}) async {
  final h =
      (await tester.runAsync(() async => ExpenseFixture()))!..deleted = true;
  await h.open();
  expect(h.box.read(expenseBackendProvider), isTrue);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: RepaintBoundary(
        key: _captureKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? darkTheme : lightTheme,
          home: const Scaffold(body: Text('목록')),
        ),
      ),
    ),
  );
  final context = tester.element(find.text('목록'));
  if (sheet) {
    AddExpenseBottomSheet.show(
      context: context,
      schedule: schedule,
      workspace: h.access.workspace,
    );
  } else {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddExpenseScreen(tripId: journey),
      ),
    );
  }
  await tester.pumpAndSettle();
  final fields = find.byType(TextField);
  await tester.enterText(fields.first, '교통');
  await tester.enterText(fields.at(sheet ? 1 : 2), '10.25');
  await tester.enterText(fields.at(sheet ? 2 : 3), '1300.5');
  await tester.enterText(fields.at(sheet ? 3 : 1), _memo);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  return h;
}

Future<void> _capture(WidgetTester tester, String name) async {
  const dir = String.fromEnvironment('PAYER_UI_DIR');
  if (dir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(dir).create(recursive: true);
    await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}
