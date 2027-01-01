import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/shopping/screens/trip_shopping_tab.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../tool/profile_support/fixture.dart' show ProfileCache;
import 'purchase_fixture.dart';

const _trip = '524fe291-a603-453f-a733-960d970d9012';
const _stamp = '2026-09-01T00:00:00Z';
const _later = '2026-09-02T00:00:00Z';

http.Response _json(http.Request request, Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)), 200, request: request,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUpAll(loadFonts);
  // 마친 여행의 홈은 사진을 읽는다. 그 답이 늦거나 오지 않아도 산 것은 적힌다.
  for (final (name, photos) in <(String, Future<http.Response> Function()?)>[
    ('', null),
    (' while photos never answer', () => Completer<http.Response>().future),
  ]) {
    testWidgets('private-only-once: linked retry survives a workspace loading frame$name', (tester) async {
      var purchased = false;
      await exerciseRetry(tester, trip: _trip, user: buyer, photos: photos, shopping: (request) async {
        const item = '22e490ea-55a4-4496-8dd1-56d26274ea01';
        if (request.method == 'GET') {
          return _json(request, [
            {
              'id': item, 'trip_id': _trip, 'created_by': buyer, 'name': '선물',
              'created_at': _stamp, 'updated_at': purchased ? _later : _stamp,
              'currency': 'USD', 'actual_price': '10.25', 'is_purchased': purchased,
            },
          ]);
        }
        purchased = true;
        return _json(request, {
          'buyer': buyer, 'trip_id': _trip, 'item_id': item, 'currency': 'USD',
          'actual_minor': '1025', 'request_id': jsonDecode(request.body)['request_id'],
          'is_purchased': true, 'updated_at': _later, 'created': false,
          'expense_id': 'c7d22c82-a9e5-4958-805e-51976c30cc84',
        });
      });
    });
  }
}

Future<void> exerciseRetry(
  WidgetTester tester, {
  required String trip,
  required String user,
  required Future<http.Response> Function(http.Request) shopping,
  Future<http.Response> Function()? photos,
}) async {
  final pending = <(http.Request, Completer<http.Response>)>[];
  final calls = <String>[];
  final transport = MockClient((request) async {
    final key = request.url.pathSegments.last;
    if (key == 'shopping_items' || key == 'complete_shopping_purchase') {
      final reply = Completer<http.Response>();
      calls.add('${request.method} $key');
      pending.add((request, reply));
      return reply.future;
    }
    if (key == 'photos' && photos != null) return photos();
    return _json(request, switch (key) {
      'trips' => {
        'id': trip, 'title': '여행', 'start_date': '2026-09-01',
        'end_date': '2026-09-02', 'base_currency': 'KRW',
      },
      'trip_members' => [{'user_id': user, 'role': 'editor', 'status': 'accepted'}],
      'list_trip_member_displays' => [{'id': user, 'name': '구매자'}],
      'profiles' => {'id': user, 'email': 'test@test.invalid', 'created_at': _stamp, 'base_currency': 'KRW'},
      'currency_catalog' => [
        {'code': 'KRW', 'exponent': 0, 'active': true},
        {'code': 'USD', 'exponent': 2, 'active': true},
      ],
      'trip_stops' || 'schedules' || 'schedule_votes' || 'places' ||
      'list_curated_destination_countries' => [],
      _ => throw StateError('Unexpected endpoint: $key'),
    });
  });

  Future<http.Request> deliver({bool lose = false}) async {
    final (request, reply) = pending.single;
    pending.clear();
    final response = (await tester.runAsync(() => shopping(request)))!;
    expect(response.statusCode, 200);
    if (request.method == 'POST') {
      expect(jsonDecode(response.body)['created'], false);
    }
    if (lose) {
      reply.completeError(const SocketException('lost reply'));
    } else {
      reply.complete(response);
    }
    await tester.pump();
    return request;
  }

  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
  final client = (await tester.runAsync(() async => SupabaseClient(
    'http://127.0.0.1', 'fixture', accessToken: () async => 'fixture', httpClient: transport,
  )))!;
  sl.pushNewScope();
  sl.registerSingleton(client);
  sl.registerSingleton(TripRepository(client: client, currentUserIdReader: () => user));
  sl.registerSingleton(CurrencyRepository(client: client));
  sl.registerSingleton(DestinationRepository(client: client));
  sl.registerSingleton(ItineraryRepository(client: client));
  addTearDown(() async {
    await sl.popScope();
    await client.dispose();
  });
  final cache = ProfileCache();
  final c = ProviderContainer(overrides: [
    currentUserProvider.overrideWith((ref) => User(
      id: user, appMetadata: const {}, userMetadata: const {},
      aud: 'authenticated', createdAt: _stamp,
    )),
    currentWorkspaceViewerProvider.overrideWith((ref) => WorkspaceViewerIdentity(userId: user, generation: 1)),
    workspaceCacheStoreProvider.overrideWithValue(cache),
    scheduleSetupStoreProvider.overrideWith((_) async => cache),
    weatherHttpClientProvider.overrideWithValue(transport),
  ]);
  addTearDown(c.dispose);
  await http.runWithClient(() async {
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: RepaintBoundary(
        key: frame,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: lightTheme,
          home: TripWorkspaceScreen(tripId: trip)),
      ),
    ));
    // 사진을 기다리는 자리는 답이 올 때까지 움직이므로 멈추기를 기다리지 않는다.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    if (photos == null) await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(WorkspaceTabBar), matching: find.text('위시리스트')));
    await tester.pump();
    await deliver();
    await tester.pumpAndSettle();
    await tester.tap(find.text('구매하기'));
    await tester.pumpAndSettle();
    expect(find.text('10.25'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '1300.5');
    await tester.tap(find.text('확인'));
    await tester.pump();
    final lost = await deliver(lose: true);
    await tester.pumpAndSettle();
    expect(find.textContaining('저장을 확인하지'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pump();
    final retry = await deliver();
    expect(jsonDecode(retry.body), jsonDecode(lost.body));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(TripShoppingTab, skipOffstage: false), findsNothing);
    expect(find.text('위시리스트를 불러오는 중...'), findsOneWidget);
    await deliver();
    await tester.pumpAndSettle();
    expect(find.byType(ShoppingPurchaseDialog), findsNothing);
    expect(find.text('구매가: 10.25 USD'), findsOneWidget);
    expect(calls, [
      'GET shopping_items', 'POST complete_shopping_purchase',
      'POST complete_shopping_purchase', 'GET shopping_items',
    ]);
    expect(find.textContaining('이미 등록한'), findsOneWidget);
    await capture(tester, 'linked-retry');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('이미 등록한'), findsNothing);
  }, () => transport);
}
