import 'dart:async';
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
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/presentation/global_currency/viewmodels/global_currency_actions.dart';
import 'package:moyeo/presentation/global_currency/widgets/trip_currency_panel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import '../expenses/expense_mutation_fixture.dart';

class _DraftFixture extends ExpenseFixture {
  _DraftFixture(this.source, this.minor) {
    hasDraft = true;
  }

  final String source;
  String minor;

  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    // A new session loads its workspace list, not the compatibility detail.
    final query = req.url.queryParameters;
    if (op == 'expenses' &&
        req.method == 'GET' &&
        query['trip_id'] == 'eq.$journey' &&
        query['select'] == '*,expense_participants(*)') {
      return http.Response('[]', 200, request: req);
    }
    final response = await super.reply(req);
    if (op != 'currency_catalog' && op != 'expense_currency_drafts') {
      return response;
    }
    final rows = jsonDecode(response.body) as List;
    if (op == 'currency_catalog') {
      rows.add({'code': 'JPY', 'exponent': 0, 'active': true});
    } else if (rows.isNotEmpty) {
      rows.single['currency'] = source;
      rows.single['total_amount_minor'] = minor;
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(rows)),
      response.statusCode,
      request: req,
      headers: response.headers,
    );
  }

  void switchTo(String user, int generation) {
    box.read(session.notifier).state = WorkspaceViewerIdentity(
      userId: user,
      generation: generation,
    );
  }
}

const _captureKey = ValueKey('draft-capture');
const _success = '환율 초안을 확정했습니다.';
const _syncFailure = '초안 확정 후 동기화 실패';
final _field = find.byType(TextFormField);
final _actions = globalCurrencyActionsProvider(journey);

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<_DraftFixture> _open(
  WidgetTester tester, {
  String source = 'JPY',
  String minor = '350',
  double width = 390,
  bool dark = false,
}) async {
  final h = (await tester.runAsync(() async => _DraftFixture(source, minor)))!;
  await h.open();
  expect(h.box.read(expenseBackendProvider), isTrue);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.box,
      child: RepaintBoundary(
        key: _captureKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? darkTheme : lightTheme,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: TripCurrencyPanel(workspace: h.access.workspace),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(ModalBarrier), findsOneWidget);
  await _tap(tester, '환율 입력 및 확정');
  expect(find.byType(ModalBarrier), findsNWidgets(2));
  return h;
}

Future<void> _capture(WidgetTester tester, String name) async {
  const dir = String.fromEnvironment('FX_DRAFT_UI');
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

void main() {
  setUpAll(() async {
    final loader = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await loader.load();
  });

  for (final width in [320, 390]) {
    for (final dark in [false, true]) {
      final tag = '$width-${dark ? "dark" : "light"}';
      testWidgets('100 JPY quote, unchanged principal $tag', (tester) async {
        final h = await _open(tester, width: width.toDouble(), dark: dark);
        expect(find.text('JPY 350'), findsOneWidget);
        await tester.enterText(_field, '930.01');
        await tester.pumpAndSettle();
        await _capture(tester, tag);
        expect(find.text('100 JPY = KRW'), findsOneWidget);
        expect(h.box.read(_actions).finalizeRateText, '9.3001');
        await _tap(tester, '확정');
        final (op, args) = h.writes.single;
        expect(op, 'finalize_expense_currency_draft');
        expect(args['p_fx_to_base'], '9.3001');
        expect(args['p_base_amount_minor'], '3255');
        expect(args['p_participant_amounts_minor'], ['3255']);
        expect(find.text(_success), findsOneWidget);
        expect(find.text('환율 대기'), findsNothing);
      });
    }
  }

  testWidgets('exact KRW and expired success notice', (tester) async {
    final h = await _open(tester, minor: '100');
    await tester.enterText(_field, '930');
    await _tap(tester, '확정');
    expect(h.writes.single.$2['p_base_amount_minor'], '930');
    expect(find.text(_success), findsOneWidget);
    h.switchTo(debtor, 2);
    await tester.pumpAndSettle();
    expect(find.text(_success), findsNothing);
  });

  testWidgets('exact shift; malformed edits cannot reuse a prior rate', (
    tester,
  ) async {
    final h = await _open(tester);
    await tester.enterText(_field, '930.01');
    for (final text in ['930.', '1e4', '', '-42']) {
      await tester.enterText(_field, text);
      expect(h.box.read(_actions).finalizeRateText, isEmpty);
    }
    await tester.enterText(_field, '930.1234567891');
    await _tap(tester, '확정');
    expect(h.writes.single.$2['p_fx_to_base'], '9.301234567891');
  });

  testWidgets('1 USD stays per unit; no display ceiling on writes', (
    tester,
  ) async {
    final h = await _open(tester, source: 'USD', minor: '1025');
    expect(find.text('1 USD = KRW'), findsOneWidget);
    await tester.enterText(_field, '1300.5');
    await _tap(tester, '확정');
    expect(h.writes.single.$2['p_fx_to_base'], '1300.5');
    expect(h.writes.single.$2['p_base_amount_minor'], '13330');
  });

  testWidgets('KRW to KRW uses exactly one without input', (tester) async {
    final h = await _open(tester, source: 'KRW');
    expect(_field, findsNothing);
    await _tap(tester, '확정');
    expect(h.writes.single.$2['p_fx_kind'], 'same_currency');
    expect(h.writes.single.$2['p_fx_to_base'], '1');
    expect(h.writes.single.$2['p_base_amount_minor'], '350');
  });

  testWidgets('cancel, reopen and reject malformed quote', (tester) async {
    final h = await _open(tester);
    await tester.enterText(_field, '930');
    await _tap(tester, '취소');
    await _tap(tester, '환율 입력 및 확정');
    expect(find.text('930'), findsNothing);
    await tester.enterText(_field, '9..1');
    await _tap(tester, '확정');
    expect(h.writes, isEmpty);
    expect(find.text(_success), findsNothing);
  });

  for (final user in [debtor, writer]) {
    testWidgets('open modal revoked on viewer change to $user:2', (
      tester,
    ) async {
      final h = await _open(tester, source: 'USD');
      await tester.enterText(_field, '100');
      h.switchTo(user, 2);
      await tester.pump();
      expect(find.text('100'), findsNothing);
      expect(find.text('환율 초안 확정'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(ModalBarrier), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isFalse);
      expect(h.box.read(_actions).finalizeRateText, isEmpty);
      expect(h.writes, isEmpty);
    });
  }

  testWidgets('pending confirmation cannot notify a later A-B-A', (
    tester,
  ) async {
    final h = await _open(tester);
    h.hold = Completer<void>();
    await tester.enterText(_field, '930');
    await _tap(tester, '확정');
    expect(h.writes, hasLength(1));
    await _tap(tester, '환율 입력 및 확정');
    expect(find.byType(AlertDialog), findsNothing);
    await _capture(tester, 'pending');
    h.switchTo(debtor, 2);
    await tester.pump();
    h.switchTo(writer, 3);
    await tester.pump();
    h.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(h.writes, hasLength(1));
    await _capture(tester, 'returned');
  });

  testWidgets('saved but sync failed: retry reads only', (tester) async {
    final h = await _open(tester, source: 'USD');
    await tester.enterText(_field, '100');
    h.offline = true;
    await _tap(tester, '확정');
    final status = workspaceReadStatusProvider(journey);
    expect(h.box.read(status).savedButRefreshFailed, isTrue);
    expect(find.text(_success), findsNothing);
    expect(find.text(_syncFailure), findsOneWidget);
    await _capture(tester, 'sync-failed');
    final before = h.snapshots;
    h.offline = false;
    await _tap(tester, '다시 불러오기');
    expect(h.snapshots, before + 1);
    expect(h.box.read(status).savedButRefreshFailed, isFalse);
    expect(h.writes, hasLength(1));
    expect(find.text('환율 입력 및 확정'), findsNothing);
  });

  testWidgets('unknown acknowledgement is not success', (tester) async {
    final h = await _open(tester);
    h.malformed = 'unknown';
    await tester.enterText(_field, '930.01');
    await _tap(tester, '확정');
    expect(
      find.textContaining(ExpenseWriteError.unknown.message),
      findsOneWidget,
    );
    expect(find.text(_success), findsNothing);
    expect(h.writes, hasLength(1));
  });

  testWidgets('stale principal rejected after a concurrent edit', (
    tester,
  ) async {
    final h = await _open(tester);
    await tester.enterText(_field, '930.01');
    h.minor = '351';
    h.revision++;
    await h.box
        .read(currentUserTripWorkspaceProvider(journey).notifier)
        .refreshSections(expenseSection);
    await tester.pumpAndSettle();
    await _tap(tester, '확정');
    expect(h.writes, isEmpty);
    expect(
      find.textContaining(ExpenseWriteError.stale.message),
      findsOneWidget,
    );
  });

  testWidgets('unknown source cannot finalize', (tester) async {
    final h = await _open(tester, source: 'ZZZ');
    expect(find.text('1 ZZZ = KRW'), findsOneWidget);
    await tester.enterText(_field, '123');
    await _tap(tester, '확정');
    expect(h.writes, isEmpty);
    expect(find.textContaining('초안 확정 실패'), findsOneWidget);
  });

  testWidgets('viewer changes before the old confirm tap is dispatched', (
    tester,
  ) async {
    final h = await _open(tester);
    await tester.enterText(_field, '930.01');
    h.switchTo(debtor, 2);
    await _tap(tester, '확정');
    expect(h.writes, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('queued feedback cannot survive an account change', (
    tester,
  ) async {
    final h = await _open(tester);
    h.malformed = 'unknown';
    await tester.enterText(_field, '930');
    await _tap(tester, '확정');
    expect(
      find.textContaining(ExpenseWriteError.unknown.message),
      findsOneWidget,
    );
    h.malformed = null;
    await _tap(tester, '환율 입력 및 확정');
    await tester.enterText(_field, '930');
    await _tap(tester, '확정');
    h.switchTo(debtor, 2);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
