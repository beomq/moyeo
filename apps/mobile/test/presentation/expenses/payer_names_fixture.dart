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
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';

import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';
import 'settlement_batch_fixture.dart';

mixin _Displays on ExpenseFixture {
  final names = {writer: '작성자', payer: '동행인', debtor: '동행인'};
  bool reverse = false;

  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    final response = await super.reply(req);
    if (op != 'list_trip_member_displays' && op != 'trip_members') {
      return response;
    }
    final rows = jsonDecode(response.body) as List;
    if (op == 'list_trip_member_displays') {
      for (final row in rows) {
        row['name'] = names[row['id']];
      }
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(reverse ? rows.reversed.toList() : rows)),
      200,
      headers: response.headers,
      request: req,
    );
  }
}

class NamedTrip extends ExpenseFixture with _Displays {
  NamedTrip() {
    deleted = true;
  }
}

class NumberedReceipt extends BatchFixture with _Displays {
  NumberedReceipt() : super(user: payer, stage: 'open') {
    names.addAll({payer: '동행인 (1)', debtor: ' 동행인 ', writer: '동행인'});
  }
}

Future<void> loadNameFonts() async {
  final font = FontLoader('SUIT');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    font.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
  }
  await font.load();
  await (FontLoader('MaterialIcons')..addFont(
    File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView),
  )).load();
}

const _key = ValueKey('names-capture');

Future<void> mountNames(
  WidgetTester t,
  ExpenseFixture h, {
  bool narrow = false,
}) async {
  await h.open();
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = narrow ? const Size(320, 640) : const Size(402, 874);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: RepaintBoundary(
        key: _key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: narrow ? darkTheme : lightTheme,
          home: Scaffold(
            body:
                h is NumberedReceipt
                    ? WorkspaceExpenses(workspace: h.access.workspace)
                    : const Text('목록'),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> openForm(WidgetTester t, NamedTrip h, bool sheet) async {
  final context = t.element(find.text('목록'));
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
  await t.pumpAndSettle();
  final fields = find.byType(TextField);
  await t.enterText(fields.first, '교통');
  await t.enterText(fields.at(sheet ? 1 : 2), '10.25');
  await t.enterText(fields.at(sheet ? 2 : 3), '1300.5');
  await t.enterText(fields.at(sheet ? 3 : 1), '메모');
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
}

Future<void> press(WidgetTester t, Finder target) async {
  await Scrollable.ensureVisible(t.element(target), alignment: .5);
  await t.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> captureNames(WidgetTester t, String name) async {
  const dir = String.fromEnvironment('PAYER_NAMES_UI');
  if (dir.isEmpty) return;
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  await t.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(dir).create(recursive: true);
      await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
