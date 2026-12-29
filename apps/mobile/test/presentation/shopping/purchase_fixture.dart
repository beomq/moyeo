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
import 'package:http/testing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/shopping_purchase_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/shopping/screens/trip_shopping_tab.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../support/flutter_sdk.dart';

const buyer = 'd7b22c82-a9e5-4958-805e-51976c30cc84';
final viewer = StateProvider((ref) => const WorkspaceViewerIdentity(userId: buyer, generation: 1));
const frame = Key('purchase-frame');

Future<void> loadFonts() async {
  final loader = FontLoader('SUIT');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
  }
  await loader.load();
  await (FontLoader('MaterialIcons')
    ..addFont(File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView))).load();
}

Future<void> capture(WidgetTester tester, String name) async {
  const output = String.fromEnvironment('SHOPPING_UI');
  if (output.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(frame));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(output).create(recursive: true);
      await File('$output/$name.png').writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

class Stats extends MyPageStatsNotifier {
  int reads = 0;
  @override
  MyPageStats build() => MyPageStats(totalTrips: ++reads);
}

class Boundary extends CurrentUserTripWorkspaceViewModel {
  Boundary(this.workspace);
  final TripWorkspace workspace;
  final writes = <Set<WorkspaceSection>>[];
  final reads = <Set<WorkspaceSection>>[];
  int retries = 0;
  bool failRead = false;

  @override
  TripWorkspaceState build(String tripId) => TripWorkspaceState.success(workspace);

  @override
  Future<Result<TripWorkspace, Exception>> refreshSections(
    Set<WorkspaceSection> sections, {bool afterWrite = false}
  ) async {
    if (!afterWrite) {
      reads.add(sections);
      return Result.success(workspace);
    }
    writes.add(sections);
    if (failRead) {
      ref.read(workspaceReadStatusProvider(arg).notifier).state =
          WorkspaceReadStatus(failed: sections, saved: true);
      return Result.failure(Exception('offline'));
    }
    return Result.success(workspace);
  }

  @override
  Future<Result<TripWorkspace, Exception>> retryFailedReads() async {
    retries++;
    return Result.success(workspace);
  }
}

class Surface {
  Surface(this.item);
  final ShoppingItem item;
  final stats = Stats();
  late final Boundary boundary;
  late final ProviderContainer container;
  final requests = <Map<String, dynamic>>[];
  Completer<void>? hold;
  bool lose = false;
  bool linked = false;
  Map<String, Object?> patch = {};
  String? price = '10.2500';
  String? actual;
  int count = 1;
  final offsets = <int>[];
  bool _loadingPages = false;
  final visible = ValueNotifier(true);
  int priceReads = 0;
  int catalogReads = 0;
  bool cached = false;
  bool stale = false;
  bool emptyPatch = false;
  final patches = <Map<String, dynamic>>[];

  Future<void> mount(WidgetTester tester, {String role = 'editor',
      double width = 390, bool dark = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, width == 320 ? 640 : 900);
    addTearDown(tester.view.reset);
    var workspace = TripWorkspace(
      trip: Trip(id: item.tripId, title: '겨울 여행', startDate: '2026-12-21',
          endDate: '2026-12-23', description: '', baseCurrency: 'KRW'),
      members: [TripMember(id: buyer, name: '여행자', role: role, status: 'accepted')],
      schedules: const [], scheduleVotes: const [], places: const [],
      expenses: const [], photos: const [], shoppingItems: [
        item.copyWith(targetPriceText: price, actualPriceText: actual),
      ],
    );
    late SupabaseClient client;
    await tester.runAsync(() async {
      client = SupabaseClient('http://127.0.0.1', 'synthetic',
          accessToken: () async => 'synthetic', httpClient: MockClient(_http));
      if (count > 1) {
        _loadingPages = true;
        final repo = TripRepository(client: client, currentUserIdReader: () => buyer);
        final page = await repo.getWorkspaceSections(
          item.tripId, {WorkspaceSection.shopping}, base: workspace,
        );
        _loadingPages = false;
        workspace = page.when(success: (data) => data, failure: (e) => throw e);
      }
    });
    addTearDown(client.dispose);
    boundary = Boundary(workspace);
    container = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
      shoppingPurchaseRepositoryProvider.overrideWithValue(ShoppingPurchaseRepository(client)),
      currencyRepositoryProvider.overrideWithValue(CurrencyRepository(client: client)),
      myPageStatsProvider.overrideWith(() => stats),
      currentUserTripWorkspaceProvider.overrideWith(() => boundary),
      workspaceReadStatusProvider.overrideWith((ref, id) => WorkspaceReadStatus(
        loaded: cached ? {} : {WorkspaceSection.shopping, WorkspaceSection.members, WorkspaceSection.metadata},
      )),
    ]);
    addTearDown(container.dispose);
    container.listen(myPageStatsProvider, (_, _) {}, fireImmediately: true);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(key: frame, child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? darkTheme : lightTheme,
        home: Scaffold(body: ValueListenableBuilder(
          valueListenable: visible,
          builder: (_, show, _) => show ? TripShoppingTab(workspace: workspace) : const SizedBox(),
        )),
      )),
    ));
    await tester.pumpAndSettle();
    expect(boundary.writes, isEmpty);
    expect(stats.reads, 1);
    await tester.tap(find.text(item.isPurchased ? '구매 표시 해제' : '구매하기').first);
    await tester.pumpAndSettle();
  }

  Future<http.Response> _http(http.Request request) async {
    http.Response respond(Object value) => http.Response.bytes(
      utf8.encode(jsonEncode(value)), 200, request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    switch (request.url.pathSegments.last) {
      case 'currency_catalog':
        catalogReads++;
        return respond([
          for (final e in {'KRW': 0, 'KWD': 3, 'USD': 2, 'CLF': 4}.entries)
            {'code': e.key, 'exponent': e.value, 'active': true},
        ]);
      case 'shopping_items':
        if (request.method == 'PATCH') {
          expect(request.url.queryParameters['updated_at'], 'eq.${item.updatedAt}');
          patches.add(jsonDecode(request.body) as Map<String, dynamic>);
          return respond(emptyPatch ? [] : [
            {'id': item.id, 'trip_id': item.tripId, 'is_purchased': false,
             'updated_at': '2026-12-22T01:00:00Z'},
          ]);
        }
        expect(request.method, 'GET');
        if (_loadingPages) {
          final params = request.url.queryParameters;
          expect(params['select'], contains('target_price::text,actual_price::text'));
          final start = int.parse(params['offset']!);
          final end = start + int.parse(params['limit']!);
          offsets.add(start);
          return respond([
            for (var i = start; i < end && i < count; i++)
              {
                'id': '22e490ea-55a4-4496-8dd1-${i.toString().padLeft(12, '0')}',
                'trip_id': item.tripId, 'name': item.name, 'currency': item.currency,
                'created_by': item.createdBy, 'created_at': item.createdAt,
                'updated_at': item.updatedAt, 'target_price': price,
                'actual_price': i == count - 1 ? '90071992547409.93' : null,
              },
          ]);
        }
        priceReads++;
        fail('unexpected second shopping read');
      case 'complete_shopping_purchase':
        expect(request.headers['x-shopping-viewer'], buyer);
        expect(request.headers['x-shopping-base'], 'KRW');
        expect(request.headers['x-shopping-trip'], item.tripId);
        final input = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(input);
        if (stale) {
          return http.Response('{"code":"P0001","message":"stale"}', 400, request: request);
        }
        if (hold != null) await hold!.future;
        if (lose) throw const SocketException('reply lost');
        final register = input['add_private'] == true;
        return respond({
          'item_id': item.id, 'trip_id': item.tripId, 'buyer': buyer,
          'request_id': input['request_id'], 'currency': item.currency,
          'actual_minor': input['actual_minor'], 'updated_at': '2026-12-22T01:00:00Z',
          'is_purchased': true, 'created': register && !linked,
          'expense_id': register || linked ? 'c7d22c82-a9e5-4958-805e-51976c30cc84' : null,
          ...patch,
        });
      default:
        fail('unexpected route ${request.url.path}');
    }
  }
}
