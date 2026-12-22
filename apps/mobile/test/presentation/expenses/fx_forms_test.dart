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
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/widgets/add_expense_bottom_sheet.dart';

import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';

class _FxFixture extends ExpenseFixture {
  @override
  Future<http.Response> reply(http.Request req) async {
    if (req.url.pathSegments.last != 'currency_catalog') {
      return super.reply(req);
    }
    return http.Response(
      jsonEncode([
        for (final code in ['KRW', 'USD', 'JPY', 'IDR', 'VND', 'KHR', 'EUR'])
          {
            'code': code,
            'exponent': ['USD', 'EUR', 'IDR', 'KHR'].contains(code) ? 2 : 0,
            'active': true,
          },
      ]),
      200,
      request: req,
      headers: {'content-type': 'application/json'},
    );
  }

  @override
  Map<String, dynamic> get row {
    // 110 JPY at the original bank rate still rounds to the fixture's 1025 KRW.
    final data = super.row;
    data.addAll({
      'currency': 'JPY',
      'total_amount': 110,
      'fx_rate': 9.320000000001,
    });
    data['ledger'].addAll({
      'original_currency': 'JPY',
      'original_amount_minor': '110',
      'fx_to_base': '9.320000000001',
    });
    return data;
  }
}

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
    final submit = sheet ? '경비 등록' : '등록 완료';
    final fields = find.byType(TextField);
    final rate = fields.at(sheet ? 2 : 3);
    for (final dark in [false, true]) {
      testWidgets('350 JPY manual quote sheet=$sheet dark=$dark', (
        tester,
      ) async {
        final h = await _open(tester, sheet, dark: dark);
        await _choose(tester, 'JPY');
        await tester.enterText(rate, '930.01');
        await _center(tester, rate);
        await _capture(
          tester,
          '${sheet ? "sheet" : "screen"}-${dark ? "dark" : "light"}',
        );
        await _save(tester, submit);
        final (op, body) = h.writes.single;
        expect(op, 'create_expense_v2');
        expect(body['p_original_currency'], 'JPY');
        expect(body['p_original_amount_minor'], '350');
        expect(body['p_fx_to_base'], '9.3001');
        expect(body['p_fx_kind'], 'manual_actual');
        expect(body['p_base_amount_minor'], '3255');
        expect(body['p_schedule_id'], sheet ? schedule.id : null);
      });
    }

    testWidgets('quote labels and re-selection sheet=$sheet', (tester) async {
      final h = await _open(tester, sheet);
      for (final code in ['IDR', 'VND', 'KHR', 'JPY', 'EUR', 'USD']) {
        await _choose(tester, code);
        expect(tester.widget<TextField>(rate).controller!.text, isEmpty);
        await tester.enterText(rate, '1300.5');
        await tester.pumpAndSettle();
        final unit = code == 'USD' || code == 'EUR' ? 1 : 100;
        expect(find.textContaining('$unit $code당 KRW'), findsOneWidget);
      }
      await _choose(tester, 'USD');
      expect(tester.widget<TextField>(rate).controller!.text, '1300.5');
      await _save(tester, submit);
      expect(h.writes.single.$2['p_fx_to_base'], '1300.5');
    });

    testWidgets('malformed and excess precision then draft sheet=$sheet', (
      tester,
    ) async {
      final h = await _open(tester, sheet);
      await _choose(tester, 'JPY');
      for (final invalid in ['9..3', '930.00000000001']) {
        await tester.enterText(rate, invalid);
        await _save(tester, submit);
        expect(h.writes, isEmpty);
        expect(find.textContaining(RegExp('환율을 (입력|확인)해 주세요')), findsOneWidget);
        expect(tester.widget<TextField>(rate).controller!.text, invalid);
      }
      await tester.enterText(rate, '');
      await _save(tester, submit);
      expect(h.writes.single.$1, 'save_expense_currency_draft');
      expect(h.writes.single.$2.containsKey('p_fx_to_base'), isFalse);
    });

    testWidgets('same currency ignores previous quote sheet=$sheet', (
      tester,
    ) async {
      final h = await _open(tester, sheet);
      await tester.enterText(rate, '1300.5');
      await _choose(tester, 'KRW');
      await _save(tester, submit);
      expect(h.writes.single.$2['p_fx_to_base'], '1');
      expect(h.writes.single.$2['p_fx_kind'], 'same_currency');
    });
  }

  testWidgets('JPY reference survives memo, reopen and principal change', (
    tester,
  ) async {
    final h = await _open(tester, false, edit: true);
    expect(find.text('932.0000000001'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '저녁');
    await _save(tester, '수정 완료');
    expect(h.writes.single.$2['p_data'], {
      'memo': {'memo': '저녁'},
    });
    await _push(tester, h, false, true);
    expect(find.text('저녁'), findsOneWidget);
    expect(find.text('932.0000000001'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), '111');
    await _save(tester, '수정 완료');
    final data = h.writes.last.$2['p_data'];
    expect(data['fx_to_base'], '9.320000000001');
    expect(data['fx_kind'], 'reference');
    expect(data['provider'], 'bank');
    expect(data['original_amount_minor'], '111');
  });
}

Future<_FxFixture> _open(
  WidgetTester tester,
  bool sheet, {
  bool edit = false,
  bool dark = false,
}) async {
  final h = (await tester.runAsync(() async => _FxFixture()))!;
  await h.open();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 568);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: RepaintBoundary(
        key: const ValueKey('fx'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? darkTheme : lightTheme,
          home: const Scaffold(body: Text('목록')),
        ),
      ),
    ),
  );
  await _push(tester, h, sheet, edit);
  if (!edit) {
    final fields = find.byType(TextField);
    if (!sheet) await tester.enterText(fields.first, '점심 식사');
    await tester.enterText(fields.at(sheet ? 1 : 2), '350');
  }
  return h;
}

Future<void> _push(
  WidgetTester tester,
  _FxFixture h,
  bool sheet,
  bool edit,
) async {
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
        builder:
            (_) => AddExpenseScreen(
              tripId: journey,
              expenseId: edit ? mealId : null,
            ),
      ),
    );
  }
  await tester.pumpAndSettle();
}

Future<void> _center(WidgetTester tester, Finder target) async {
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
}

Future<void> _choose(WidgetTester tester, String code) async {
  final dropdown = find.byType(CustomDropdownFormField<String>).first;
  await _center(tester, dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  final option = find.textContaining(RegExp('^$code')).last;
  await _center(tester, option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester, String label) async {
  final button = find.text(label);
  await _center(tester, button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  const dir = String.fromEnvironment('FX_FORMS_UI_DIR');
  if (dir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('fx')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(dir).create(recursive: true);
    await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}
