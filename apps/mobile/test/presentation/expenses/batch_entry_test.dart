import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import '../../support/flutter_sdk.dart';
import 'expense_mutation_fixture.dart';
import 'settlement_batch_fixture.dart';
import 'settlement_batch_flow_test.dart' show capture, tap;

class _Entry extends BatchFixture {
  _Entry(bool owner)
    : super(user: owner ? writer : payer, stage: owner ? 'pending' : 'open');

  final calls = <String>[];

  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    calls.add(op);
    if (op == 'photos' || op == 'trip_stops' || op == 'trip_currency_summary' || op == 'personal_itinerary_preferences') {
      return http.Response('[]', 200, request: req, headers: {
        'content-type': 'application/json',
      });
    }
    return super.reply(req);
  }
}

void main() {
  testWidgets('a notice about money opens the expenses, and again when it asks again', (
    tester,
  ) async {
    final h = (await tester.runAsync(() async => _Entry(true)))!;
    SharedPreferences.setMockInitialValues({});
    sl.registerSingleton(DestinationRepository(client: h.client));
    addTearDown(() => sl.unregister<DestinationRepository>());
    sl.registerSingleton(ItineraryRepository(client: h.client));
    addTearDown(() => sl.unregister<ItineraryRepository>());
    int selected() => tester.widget<WorkspaceTabBar>(find.byType(WorkspaceTabBar)).selectedIndex;
    Future<void> show(Object? request, {bool expenses = true}) async {
      await tester.pumpWidget(UncontrolledProviderScope(
        container: h.box,
        child: MaterialApp(theme: lightTheme, home: TripWorkspaceScreen(
          tripId: journey, openExpenses: expenses, request: request,
        )),
      ));
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      await show('first');
      expect(selected(), 2);
      await tester.tap(find.descendant(
        of: find.byType(WorkspaceTabBar), matching: find.text('홈'),
      ));
      await tester.pumpAndSettle();
      await show('first');
      expect(selected(), 0);
      await show('second');
      expect(selected(), 2);
      await show(null, expenses: false);
      expect(selected(), 2);
    }, () => MockClient((req) async => http.Response(
      '{"base_code":"KRW","rates":{"KRW":1}}', 200, request: req,
    )));
  });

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

  for (final owner in [true, false]) {
    final role = owner ? 'owner' : 'viewer';
    testWidgets('cold workspace: $role first entry needs no manual reload', (
      tester,
    ) async {
      final h = (await tester.runAsync(() async => _Entry(owner)))!;
      SharedPreferences.setMockInitialValues({});
      sl.registerSingleton(DestinationRepository(client: h.client));
      addTearDown(() => sl.unregister<DestinationRepository>());
      sl.registerSingleton(ItineraryRepository(client: h.client));
      addTearDown(() => sl.unregister<ItineraryRepository>());
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(402, 874);
      addTearDown(tester.view.reset);
      await http.runWithClient(() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.box,
            child: RepaintBoundary(
              key: const ValueKey('batch-capture'),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: lightTheme,
                home: TripWorkspaceScreen(tripId: journey),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(h.snapshots, 0);
        expect(h.calls, isNot(contains('trip_expense_page')));
        await tester.tap(find.descendant(
          of: find.byType(WorkspaceTabBar),
          matching: find.text('경비'),
        ));
        await tester.pumpAndSettle();
        final status = h.box.read(workspaceReadStatusProvider(journey));
        expect(status.canWrite(WorkspaceSection.members), isTrue);
        expect(status.loaded, isNot(contains(WorkspaceSection.expenses)));
        final read = h.box.read(settlementProvider(journey)).requireValue;
        expect(read.complete && read.current, isTrue);
        expect(h.previews, 0);
        // 마친 여행의 홈은 사진을 한 번 읽는다. 정산은 사진을 더 묻지 않는다.
        expect(h.calls.where((call) => call == 'photos'), hasLength(1));
        final before = h.calls.length;
        const entry = '정산하기';
        await tap(tester, entry);
        await capture(tester, role);
        expect(find.text('경비와 멤버 정보를 모두 불러와야 해요.'), findsNothing);
        expect(find.text('정산 내역을 불러오지 못했어요.'), findsNothing);
        expect(find.text('받았어요'), owner ? findsNothing : findsOneWidget);
        expect(
          find.text('이 금액으로 정산하기'),
          owner ? findsOneWidget : findsNothing,
        );
        expect(h.access.read, same(read));
        expect(h.calls.skip(before), [if (owner) 'preview_trip_settlement']);
        expect(h.writes, isEmpty);
        if (!owner) {
          await tester.pageBack();
          await tester.pumpAndSettle();
          await tap(tester, entry);
          expect(find.text('받았어요'), findsOneWidget);
          expect(h.calls.skip(before), isEmpty);
          await tap(tester, '받았어요');
          expect(find.byType(FilledButton), findsOneWidget);
        }
        h.box.read(h.session.notifier).state = WorkspaceViewerIdentity(
          userId: owner ? writer : payer,
          generation: 2,
        );
        await tester.pumpAndSettle();
        // 비구성원은 확인 창도 함께 떠 있다.
        expect(
          find.text('현재 계정으로 다시 열어 주세요.'),
          owner ? findsOneWidget : findsNWidgets(2),
        );
        expect(find.text('받았어요'), findsNothing);
        expect(find.text('이 금액으로 정산하기'), findsNothing);
        expect(read.current, isFalse);
        expect(h.snapshots, 1);
        expect(h.writes, isEmpty);
      }, () => MockClient((req) async => http.Response(
        '{"base_code":"KRW","rates":{"KRW":1}}',
        200,
        request: req,
      )));
    });
  }
}
