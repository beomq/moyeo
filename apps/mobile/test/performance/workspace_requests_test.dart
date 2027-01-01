import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/schedule/widgets/delete_schedule_dialog.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_list_viewmodel.dart';
import 'package:moyeo/presentation/global_itinerary/screens/global_itinerary_screen.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/schedule/screens/schedule_reorder_screen.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:moyeo/presentation/shopping/screens/trip_shopping_tab.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_item_card.dart';
import 'package:moyeo/presentation/shopping/widgets/shopping_purchase_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../tool/profile_support/fixture.dart' show ProfileCache;
import '../core/util/settlement_contract_test.dart' show expense;
import '../core/util/settlement_wire_test.dart' show id;
import '../support/flutter_sdk.dart';

final _viewer = StateProvider<int>((_) => 1);
final _trip = id(4);
final _dashboard = tripDashboardViewModelProvider(_trip);
const _capture = String.fromEnvironment('WORKSPACE_CAPTURE');
const _surface = Key('workspace-capture');

Future<void> _snap(WidgetTester tester, String name) async {
  if (_capture.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_surface),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final folder = await Directory(_capture).create(recursive: true);
      await File(
        '${folder.path}/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

class _PersonalDone extends ProfileCache {
  int reads = 0;
  @override
  Future<bool> isPersonalSetupComplete({
    required String userId,
    required String tripId,
  }) async {
    reads++;
    return true;
  }
}

class _Server {
  int user = 1;
  String city = '도쿄';
  String base = 'KRW';
  String role = 'owner';
  int rows = 0;
  int stops = 2;
  int gifts = 0;
  bool pricedGift = false;
  bool malformed = false;
  bool schedule = false;
  String tripEnd = '2026-09-02';
  String? scheduleDay = '2026-09-01';
  bool linked = false;
  String? description;
  final schedulePatches = <Map<String, dynamic>>[];
  String? end = '2026-09-02';
  final calls = <String, int>{};
  final fail = <String>{};
  final hold = <String, Completer<void>>{};
  final unexpected = <String>[];
  int count(String name) => calls[name] ?? 0;

  late final transport = MockClient((request) async {
    final key = switch (request.url.host) {
      'test.invalid' => request.url.pathSegments.last,
      'open.er-api.com' => 'fx',
      'api.open-meteo.com' => 'forecast',
      _ => throw StateError('unexpected host'),
    };
    calls[key] = count(key) + 1;
    final failed = fail.contains(key);
    final value = payload(key, request);
    await hold.remove(key)?.future;
    return http.Response(
      jsonEncode(failed ? {'code': 'P0001', 'message': 'offline'} : value),
      failed ? 400 : 200,
      headers: {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  });

  Object payload(String key, http.Request request) {
    const stamp = '2026-09-01T00:00:00Z';
    switch (key) {
      case 'trips':
        return {
          'id': _trip,
          'title': '여행 $user',
          'start_date': '2026-09-01',
          'end_date': tripEnd,
          'base_currency': 'KRW',
        };
      case 'trip_members':
        return [
          {'user_id': id(user), 'role': role, 'status': 'accepted'},
        ];
      case 'list_trip_member_displays':
        return [
          {'id': id(user), 'name': '동행 $user'},
        ];
      case 'profiles':
        return {
          'id': id(user),
          'email': 'test@test.invalid',
          'created_at': stamp,
          'base_currency': base,
        };
      case 'list_curated_destination_countries':
        return [
          {'iso2': 'JP', 'name_en': 'Japan', 'default_currency': 'JPY'},
        ];
      case 'upsert_trip_stop':
        if (!fail.contains(key)) {
          end = jsonDecode(request.body)['p_local_end_date'] as String?;
        }
        return (payload('trip_stops', request) as List).first;
      case 'trip_stops':
        return [
          for (var i = 1; i <= stops; i++)
            {
              'id': id(10 + i),
              'trip_id': _trip,
              'destination_id': id(7),
              'position': i,
              'visit_kind': 'planned',
              'created_at': stamp,
              'updated_at': stamp,
              'local_start_date': end == null ? null : '2026-09-01',
              'local_end_date': end,
              'destination': {
                'id': id(7),
                'scope': 'city',
                'country_iso2': 'JP',
                'city_name': city,
                'latitude': 35.68,
                'longitude': 139.69,
                'timezone': 'Asia/Tokyo',
                'resolution_source': 'catalog',
                'confirmed_at': stamp,
              },
            },
        ];
      case 'fx':
        if (malformed) {
          return {
            'rates': {base: 1, 'JPY': -3},
          };
        }
        return {
          'base_code': base,
          'rates': {base: 1, 'JPY': 0.1},
        };
      case 'forecast':
        if (malformed) return {'daily': 'wrong'};
        return {
          'current_weather': {'temperature': 22, 'weathercode': 0},
        };
      case 'currency_catalog':
        return [
          {'code': 'KRW', 'exponent': 0, 'active': true},
          {'code': 'USD', 'exponent': 2, 'active': true},
        ];
      case 'trip_settlement_snapshot':
        return {
          'revision': '1',
          'viewer_revision': '1',
          'base_currency': 'KRW',
          'exponent': 0,
          'public_count': rows,
          'visible_count': rows,
          'ledger_count': rows,
          'confirmed_total_minor': '$rows',
          'shared_total_minor': '$rows',
          'complete': true,
          'reasons': [],
          'active_batch': null,
          'balances': [
            if (rows > 0) ...[
              {
                'user_id': id(1),
                'paid_minor': '$rows',
                'owed_minor': '0',
                'net_minor': '$rows',
              },
              {
                'user_id': id(2),
                'paid_minor': '0',
                'owed_minor': '$rows',
                'net_minor': '-$rows',
              },
            ],
          ],
        };
      case 'trip_expense_page':
        if (rows == 101) {
          final first = jsonDecode(request.body)['p_after_id'] == null;
          final page = [
            for (int i = first ? 101 : 201; i <= (first ? 200 : 201); i++)
              expense(i, i + 300),
          ];
          return {
            'revision': '1',
            'viewer_revision': '1',
            'rows': page,
            'next':
                first
                    ? {'expense_date': page.last['expense_date'], 'id': id(200)}
                    : null,
          };
        }
        return {
          'revision': '1',
          'viewer_revision': '1',
          'rows': [for (var i = 101; i < 101 + rows; i++) expense(i, i + 300)],
          'next': null,
        };
      case 'move_trip_schedule':
        final ordered =
            jsonDecode(request.body)['p_ordered_days'] as Map<String, dynamic>;
        scheduleDay = ordered.keys.singleWhere(
          (key) => (ordered[key] as List).contains(id(19)),
        );
        return [
          {
            'id': id(19),
            'trip_id': _trip,
            'sort_order': 1,
            'local_start_date': scheduleDay,
            'local_end_date': null,
            'start_at': null,
            'end_at': null,
          },
        ];
      case 'schedules':
        if (request.method == 'PATCH') {
          final patch = jsonDecode(request.body) as Map<String, dynamic>;
          schedulePatches.add(patch);
          description = patch['description'] as String? ?? description;
          if (patch.containsKey('place_id')) linked = patch['place_id'] != null;
          return [];
        }
        return [
          if (schedule)
            {
              if (linked) ...{
                'place_id': id(9),
                'local_start_time': '12:00:00',
              },
              if (scheduleDay != null) 'timezone': 'Asia/Tokyo',
              'id': id(19),
              'title': '산책',
              if (description != null) 'description': description,
              'sort_order': 1,
              'trip_id': _trip,
              'created_by': id(user),
              'created_at': stamp,
              'updated_at': stamp,
              'status': 'confirmed',
              'local_start_date': scheduleDay,
            },
        ];
      case 'trip_currency_summary':
        return [
          {
            'base_currency': 'KRW',
            'confirmed_total_minor': '0',
            'draft_count': '0',
            'is_complete': true,
          },
        ];
      case 'shopping_items':
        return [
          for (var i = 0; i < gifts; i++)
            {
              'id': id(500 + i),
              'trip_id': _trip,
              'name': '선물 $i',
              'category': 'gift',
              'created_by': id(user),
              if (pricedGift) ...{'currency': 'USD', 'target_price': '10.25'},
              'created_at': stamp,
              'updated_at': stamp,
            },
        ];
      case 'places':
        return [
          if (linked)
            {
              'id': id(9),
              'trip_id': _trip,
              'name': '우에노 공원',
              'category': 'park',
              'is_wishlist': false,
              'lat': 35.7,
              'lng': 139.7,
            },
        ];
      case 'schedule_votes' ||
          'photos' ||
          'expenses' ||
          'expense_currency_drafts' ||
          'expense_currency_ledger' ||
          'personal_itinerary_preferences':
        return [];
      default:
        unexpected.add(key);
        return [];
    }
  }

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    bool dark = false,
    TargetPlatform? platform,
    bool ended = false,
    DateTime? today,
    ScheduleSetupStore? setup,
    GoRouter? router,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final client =
        (await tester.runAsync(
          () async => SupabaseClient(
            'https://test.invalid',
            'test',
            accessToken: () async => 'fixture',
            httpClient: transport,
          ),
        ))!;
    sl.pushNewScope();
    sl.registerSingleton(client);
    sl.registerSingleton(
      TripRepository(client: client, currentUserIdReader: () => id(user)),
    );
    sl.registerSingleton(CurrencyRepository(client: client));
    sl.registerSingleton(DestinationRepository(client: client));
    sl.registerSingleton(ItineraryRepository(client: client));
    addTearDown(() async {
      await sl.popScope();
      await client.dispose();
    });
    final cache = ProfileCache();
    final c = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith(
          (ref) => User(
            id: id(ref.watch(_viewer)),
            appMetadata: const {},
            userMetadata: const {},
            aud: 'authenticated',
            createdAt: '2026-01-01',
          ),
        ),
        currentWorkspaceViewerProvider.overrideWith((ref) {
          final n = ref.watch(_viewer);
          return WorkspaceViewerIdentity(userId: id(n), generation: n);
        }),
        workspaceCacheStoreProvider.overrideWithValue(cache),
        scheduleSetupStoreProvider.overrideWith((_) async => setup ?? cache),
        if (ended || today != null)
          scheduleClockProvider.overrideWithValue(
            () => today ?? DateTime(2026, 10),
          ),
        weatherNowProvider.overrideWithValue(DateTime.utc(2026, 9, 1)),
        weatherHttpClientProvider.overrideWithValue(transport),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: _surface,
          child:
              router != null
                  ? MaterialApp.router(
                    theme: lightTheme,
                    routerConfig: router,
                    debugShowCheckedModeBanner: false,
                  )
                  : MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: (dark ? darkTheme : lightTheme).copyWith(
                      platform: platform,
                    ),
                    home: TripWorkspaceScreen(tripId: _trip),
                  ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return c;
  }
}

Future<void> _tab(WidgetTester tester, String name) async {
  await tester.tap(
    find.descendant(
      of: find.byType(WorkspaceTabBar),
      matching: find.text(name),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(() async {
    final suit = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      suit.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await suit.load();
    await (FontLoader('MaterialIcons')..addFont(
      Future.value(
        ByteData.sublistView(File(materialIconsFontPath).readAsBytesSync()),
      ),
    )).load();
  });
  for (final (size, inset) in const [
    (Size(402, 874), FakeViewPadding(top: 62, bottom: 34)),
    (Size(390, 844), FakeViewPadding(top: 47, bottom: 34)),
    (Size(320, 640), FakeViewPadding(top: 20)),
  ]) {
    for (final dark in [false, true]) {
      final name = '${size.width.toInt()}-${dark ? "dark" : "light"}';
      testWidgets(
        'F3 pinned workspace reaches single gift $name',
        (tester) async {
          final server =
              _Server()
                ..rows = 5
                ..stops = 1
                ..gifts = 1
                ..pricedGift = true;
          await http.runWithClient(() async {
            tester.view.padding = inset;
            tester.view.viewPadding = inset;
            await server.mount(
              tester,
              size: size,
              dark: dark,
              platform: TargetPlatform.iOS,
              today: DateTime(2026, 9, 1),
            );
            final nested = tester.state<NestedScrollViewState>(
              find.byType(NestedScrollView),
            );
            final outer = nested.outerController.position;
            final tabs = find.byType(WorkspaceTabBar);
            final screen = tester.element(find.byType(TripWorkspaceScreen));
            expect(MediaQuery.paddingOf(screen).top, inset.top);
            expect(MediaQuery.paddingOf(screen).bottom, inset.bottom);
            expect(Theme.of(screen).platform, TargetPlatform.iOS);
            await _tab(tester, '경비');
            await tester.pumpAndSettle();
            await tester.dragFrom(
              Offset(size.width / 2, size.height * .85),
              Offset(0, -size.height * .5),
            );
            await tester.pumpAndSettle();
            expect(outer.pixels, greaterThan(0));
            expect(outer.pixels, outer.maxScrollExtent);
            final pinned = tester.getBottomLeft(tabs).dy;
            final expenses = nested.innerController.positions.single;
            final offset = expenses.pixels;
            void belowHeader(Finder target) {
              expect(
                tester.getTopLeft(target).dy,
                greaterThanOrEqualTo(pinned),
              );
              expect(target.hitTestable(), findsOneWidget);
            }

            belowHeader(find.byType(TripExpensesTab));

            Future<void> openGift(String phase) async {
              await _tab(tester, '위시리스트');
              await tester.pumpAndSettle();
              expect(outer.pixels, outer.maxScrollExtent);
              expect(tester.getBottomLeft(tabs).dy, pinned);
              final card = find.byType(ShoppingItemCard);
              final buy = find.text('구매하기');
              final filter = find.text('선물');
              await _snap(tester, '$name-$phase');
              debugPrint(
                'F3 $name $phase pinned=$pinned filter=${tester.getRect(filter)} '
                'card=${tester.getRect(card)} buy=${tester.getRect(buy)} '
                'hit=${buy.hitTestable().evaluate().length} expense=$offset',
              );
              for (final target in [
                filter,
                find.text('전체'),
                find.text('살 것 (1)'),
                card,
                find.text('선물 0'),
                buy,
              ]) {
                final rect = tester.getRect(target);
                expect(
                  rect.top,
                  greaterThanOrEqualTo(pinned),
                  reason: '$target',
                );
                expect(
                  rect.bottom,
                  lessThanOrEqualTo(size.height - inset.bottom),
                );
                expect(target.hitTestable(), findsOneWidget);
              }
              await tester.tap(buy);
              await tester.pumpAndSettle();
              expect(find.byType(ShoppingPurchaseDialog), findsOneWidget);
              expect(find.text('10.25'), findsOneWidget);
              if (phase == 'first') await _snap(tester, '$name-dialog');
              await tester.tap(find.text('취소'));
              await tester.pumpAndSettle();
              expect(find.byType(ShoppingPurchaseDialog), findsNothing);
            }

            await openGift('first');
            await tester.tap(find.text('선물'));
            await tester.pumpAndSettle();
            final shopping = nested.innerController.positions.single;
            await _tab(tester, '사진');
            belowHeader(find.text('공유된 사진 (0장)'));
            await _tab(tester, '일정');
            belowHeader(find.text('도시별'));
            await _tab(tester, '홈');
            await tester.pumpAndSettle();
            final summary = find.byType(DashboardSummaryCards);
            expect(tester.getTopLeft(summary).dy, greaterThanOrEqualTo(pinned));
            belowHeader(
              find.descendant(of: summary, matching: find.text('도쿄')),
            );
            await _snap(tester, '$name-pinned-home');
            final calls = Map.of(server.calls);
            await _tab(tester, '경비');
            expect(nested.innerController.positions.single, same(expenses));
            expect(expenses.pixels, offset);
            await openGift('return');
            expect(nested.innerController.positions.single, same(shopping));
            expect(
              tester.widget<Text>(find.text('선물')).style!.fontWeight,
              FontWeight.bold,
            );
            expect(server.count('shopping_items'), 1);
            expect(server.calls, calls);
            expect(server.unexpected, isEmpty);
          }, () => server.transport);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      );
    }
  }

  for (final size in [const Size(466, 678), const Size(402, 874)]) {
    testWidgets('첫 일정 전체와 조작을 스크롤 없이 표시한다 $size', (tester) async {
      final server =
          _Server()
            ..schedule = true
            ..linked = true;
      await http.runWithClient(() async {
        final inset = FakeViewPadding(
          right: size.width == 466 ? 84 : 0,
          top: size.width == 466 ? 0 : 62,
          bottom: 34,
        );
        tester.view.padding = inset;
        tester.view.viewPadding = inset;
        await server.mount(tester, platform: TargetPlatform.iOS, size: size);
        await _tab(tester, '일정');
        await tester.pumpAndSettle();
        final add = find.byTooltip('일정 추가');
        final card = find.byType(ScheduleTimelineItemCard).first;
        final bin = find.descendant(
          of: card,
          matching: find.byType(AppIconButton),
        );
        expect(
          find.descendant(of: card, matching: find.text('우에노 공원')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.textContaining('12:00')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('산책')),
          findsOneWidget,
        );
        expect(
          tester.getBottomLeft(card).dy,
          lessThanOrEqualTo(size.height - inset.bottom),
        );
        for (final other in [bin, find.byType(ScheduleDateSelector)]) {
          expect(tester.getRect(add).overlaps(tester.getRect(other)), isFalse);
        }
        expect(
          tester.widget<AppIconButton>(bin).variant,
          AppIconButtonVariant.neutral,
        );
        expect(tester.getSize(bin).shortestSide, greaterThanOrEqualTo(44));
        await tester.tap(bin);
        await tester.pumpAndSettle();
        expect(find.byType(DeleteScheduleDialog), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(card, findsOneWidget);
      }, () => server.transport);
    });
  }

  testWidgets('여행 조작은 글자 13 이상, 44 이상 터치와 보기 전환 옆 여백을 유지한다', (tester) async {
    final server = _Server();
    await http.runWithClient(() async {
      await server.mount(tester);
      await _tab(tester, '일정');
      await tester.pumpAndSettle();
      for (final label in ['여행 관리', '위시리스트', '순서 변경']) {
        final text = tester.widget<Text>(find.text(label).first);
        expect(text.style!.fontSize, greaterThanOrEqualTo(13), reason: label);
      }
      final manage = find.byTooltip('여행 관리');
      final order = find.byKey(const Key('schedule-reorder'));
      final left = tester.getRect(manage), right = tester.getRect(order);
      expect(left.height, greaterThanOrEqualTo(44));
      expect(left.height, right.height);
      final toggle = tester.getRect(
        find.byKey(const Key('schedule-view-toggle')),
      );
      expect(left.bottom, lessThanOrEqualTo(right.top));
      expect(toggle.center.dy, right.center.dy);
      expect(right.left - toggle.right, 8);
      expect(right.right, 390 - 16);
      final add = tester.getRect(find.byTooltip('일정 추가'));
      expect(add.height, greaterThanOrEqualTo(44));
      expect(add.top, greaterThan(right.bottom));
      expect(add.left, 16);
      expect(add.right, 390 - 16);
      expect(
        tester.getRect(find.text('위시리스트').first).right,
        lessThanOrEqualTo(382),
      );
    }, () => server.transport);
  });

  for (final (width, height, right) in [
    (466.0, 678.0, 84.0),
    (951.0, 669.0, 84.0),
    (669.0, 951.0, 0.0),
  ]) {
    testWidgets('일정 헤더와 탭 선이 화면 양끝까지 이어진다 $width', (tester) async {
      final server = _Server();
      await http.runWithClient(() async {
        final inset = FakeViewPadding(right: right, bottom: 34);
        tester.view.padding = inset;
        tester.view.viewPadding = inset;
        await server.mount(
          tester,
          size: Size(width, height),
          dark: true,
          platform: TargetPlatform.iOS,
          ended: true,
        );
        await _tab(tester, '일정');
        await tester.pumpAndSettle();
        await _snap(tester, 'schedule-${width.toInt()}');
        final tabs = tester.getRect(find.byType(WorkspaceTabBar));
        final toggle = tester.getRect(
          find.byKey(const Key('schedule-view-toggle')),
        );
        expect(toggle.right, lessThanOrEqualTo(width - right - 16));
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_surface),
        );
        final bytes = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          } finally {
            image.dispose();
          }
        });
        int pixel(double x, double y) => bytes!.getUint32(
          ((2 * y).floor() * (2 * width).round() + (2 * x).floor()) * 4,
        );
        final rows = [tabs.bottom - 0.5, tabs.bottom + 8, toggle.center.dy];
        final inside = [for (final y in rows) pixel(tabs.left + 2, y)];
        expect(inside.first, isNot(inside.last));
        for (final x in [0.0, width - 1]) {
          expect([for (final y in rows) pixel(x, y)], inside);
        }
      }, () => server.transport);
    });
  }

  testWidgets('접고 펼쳐도 다섯 탭의 선택과 가로 안전 영역을 유지한다', (tester) async {
    final server = _Server();
    await http.runWithClient(() async {
      await server.mount(tester, platform: TargetPlatform.iOS);
      final tabs = find.byType(WorkspaceTabBar);
      const names = ['홈', '일정', '경비', '사진', '위시리스트'];
      for (final (i, name) in names.indexed) {
        await _tab(tester, name);
        await tester.pumpAndSettle();
        final calls = Map.of(server.calls);
        for (final (width, height, right) in [
          (466.0, 678.0, 84.0),
          (951.0, 669.0, 84.0),
          (669.0, 951.0, 0.0),
          (466.0, 678.0, 84.0),
        ]) {
          tester.view.physicalSize = Size(width, height);
          final inset = FakeViewPadding(right: right, bottom: 34);
          tester.view.padding = inset;
          tester.view.viewPadding = inset;
          await tester.pumpAndSettle();
          expect(tester.widget<WorkspaceTabBar>(tabs).selectedIndex, i);
          expect(server.calls, calls);
          expect(tester.getSize(find.byType(Scaffold).first).width, width);
          for (final element in [
            find.text('여행 관리').first,
            tabs,
            find.byTooltip('사진 추가'),
            find.byTooltip('물건 추가'),
            find.byTooltip('경비 추가'),
            find.byTooltip('일정 추가'),
          ]) {
            for (final hit in element.evaluate()) {
              final rect = tester.getRect(
                find.byElementPredicate((e) => e == hit),
              );
              expect(
                rect.right,
                lessThanOrEqualTo(width - right),
                reason: '$name $width $element',
              );
            }
          }
          expect(tester.takeException(), isNull);
        }
      }
    }, () => server.transport);
  });

  testWidgets('여행 설정을 읽는 동안과 실패했을 때도 일정은 사용할 수 있다', (tester) async {
    const key = 'personal_itinerary_preferences';
    final server = _Server()..fail.add(key);
    final pending = server.hold[key] = Completer<void>();
    await http.runWithClient(() async {
      await server.mount(tester);
      final loading = find.byKey(const Key('schedule-setup-loading'));
      final error = find.byKey(const Key('schedule-setup-error'));
      expect(loading, findsOneWidget);
      await _tab(tester, '일정');
      expect(loading, findsNothing);
      pending.complete();
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      expect(find.byType(ScheduleDateSelector), findsOneWidget);
      await _tab(tester, '홈');
      expect(error, findsOneWidget);
      server.fail.clear();
      await tester.tap(
        find.descendant(of: error, matching: find.text('다시 시도')),
      );
      await tester.pumpAndSettle();
      expect(server.count(key), 2);
      expect(error, findsNothing);
    }, () => server.transport);
  });

  testWidgets('종료 여행과 미설정 날짜의 안내는 일정 대신 홈에만 보인다', (tester) async {
    final server = _Server()..stops = 0;
    await http.runWithClient(() async {
      await server.mount(tester, ended: true);
      await tester.pumpAndSettle();
      final manage = find.byKey(const Key('schedule-trip-management-prompt'));
      final record = find.byKey(const Key('schedule-visit-map-import'));
      expect(manage, findsOneWidget);
      expect(record, findsOneWidget);
      await tester.tap(manage);
      await tester.pumpAndSettle();
      expect(find.text('방문 도시와 날짜 관리'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tab(tester, '일정');
      expect(manage, findsNothing);
      expect(record, findsNothing);
    }, () => server.transport);
  });

  for (final failure in [null, 'upsert_trip_stop', 'trip_stops']) {
    testWidgets('홈에서 도시 날짜 저장 후 복귀: ${failure ?? '성공'}', (tester) async {
      final server =
          _Server()
            ..stops = 1
            ..end = null;
      final setup = _PersonalDone();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => TripWorkspaceScreen(tripId: _trip),
          ),
          GoRoute(
            path: '/trips/:id/route',
            builder:
                (_, state) =>
                    TripRouteEditorScreen(tripId: state.pathParameters['id']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await http.runWithClient(() async {
        await server.mount(tester, router: router, setup: setup, ended: true);
        await tester.pumpAndSettle();
        final prompt = find.text('여행 날짜 설정');
        expect(prompt, findsOneWidget);
        await _snap(tester, 'before-$failure');
        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tap(prompt);
        await tap(find.byKey(const Key('workspace-route-editor')));
        await tap(find.byTooltip('구간 수정'));
        await tap(find.byKey(const Key('stop-date-range')));
        await tap(find.text('Save'));
        if (failure != null) server.fail.add(failure);
        final reads = server.count('trip_stops');
        final checks = setup.reads;
        await tap(find.byKey(const Key('save-stop-edit')));
        expect(server.count('upsert_trip_stop'), 1);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(TripWorkspaceScreen), findsOneWidget);
        await _snap(tester, 'back-$failure');
        final rejected = failure == 'upsert_trip_stop';
        expect(server.end, rejected ? isNull : '2026-09-01');
        expect(prompt, rejected ? findsOneWidget : findsNothing);
        expect(
          find.byKey(const Key('schedule-setup-error')),
          failure == 'trip_stops' ? findsOneWidget : findsNothing,
        );
        expect(server.count('trip_stops'), reads + (rejected ? 0 : 1));
        expect(setup.reads, checks + (rejected ? 0 : 1));
      }, () => server.transport);
    });
  }

  for (final switchUser in [false, true]) {
    testWidgets('도시 날짜 저장 대기 중 ${switchUser ? '계정 변경' : '홈 닫기'}', (
      tester,
    ) async {
      final server = _Server();
      final setup = _PersonalDone();
      await http.runWithClient(() async {
        final c = await server.mount(tester, setup: setup);
        await tester.pumpAndSettle();
        final route = tripRouteEditorControllerProvider(_trip);
        final sub = c.listen(route, (_, _) {});
        addTearDown(sub.close);
        await tester.pump();
        final held = server.hold['upsert_trip_stop'] = Completer<void>();
        final edit = c
            .read(route.notifier)
            .edit(
              stop: c.read(route).stops.first,
              startDate: '2026-09-01',
              endDate: '2026-09-01',
              timezone: 'Asia/Tokyo',
              tripBounds: TripDateBounds.parse('2026-09-01', '2026-09-02'),
            );
        await tester.pump();
        expect(server.hold, isEmpty);
        if (switchUser) {
          server.user = 2;
          c.read(_viewer.notifier).state = 2;
        } else {
          await tester.pumpWidget(const SizedBox.shrink());
        }
        await tester.pumpAndSettle();
        final checks = setup.reads;
        final reads = server.count('trip_stops');
        held.complete();
        expect(await edit, !switchUser);
        await tester.pumpAndSettle();
        expect(setup.reads, checks);
        expect(server.count('trip_stops'), reads + (switchUser ? 0 : 1));
      }, () => server.transport);
    });
  }

  testWidgets('떠나는 날 뉴욕에서는 도쿄가 이미 다음 날이어도 첫날을 연다', (tester) async {
    final server =
        _Server()
          ..schedule = true
          ..tripEnd = '2026-09-03'
          ..scheduleDay = '2026-09-01';
    await http.runWithClient(() async {
      await server.mount(
        tester,
        today: ZonedScheduleTime.atLocation(
          DateTime.utc(2026, 9, 1, 16),
          'America/New_York',
        ),
      );
      await _tab(tester, '일정');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ScheduleDateSelector>(find.byType(ScheduleDateSelector))
            .selectedDate,
        '2026-09-01',
      );
    }, () => server.transport);
  });

  for (final day in [0, 3, 4]) {
    testWidgets('일정 첫날 선택 및 직접 고른 날 유지: 9/$day', (tester) async {
      final server =
          _Server()
            ..schedule = true
            ..tripEnd = '2026-09-03'
            ..scheduleDay = '2026-09-03';
      await http.runWithClient(() async {
        // 여행하는 도쿄에 있는 휴대폰의 낮 12시.
        final c = await server.mount(
          tester,
          today: ZonedScheduleTime.atLocation(
            DateTime.utc(2026, 9, day, 3),
            'Asia/Tokyo',
          ),
        );
        await _tab(tester, '일정');
        await tester.pumpAndSettle();
        final selector = find.byType(ScheduleDateSelector);
        String selected() =>
            tester.widget<ScheduleDateSelector>(selector).selectedDate;
        expect(selected(), day == 3 ? '2026-09-03' : '2026-09-01');
        expect(find.text('산책'), day == 3 ? findsOneWidget : findsNothing);
        await tester.tap(
          find.descendant(of: selector, matching: find.text('2')),
        );
        await tester.pumpAndSettle();
        server.scheduleDay = '2026-09-02';
        await c
            .read(currentUserTripWorkspaceProvider(_trip).notifier)
            .refreshSections({WorkspaceSection.schedules});
        await tester.pumpAndSettle();
        expect(selected(), '2026-09-02');
        expect(find.text('산책'), findsOneWidget);
      }, () => server.transport);
    });
  }

  testWidgets('기간 밖: 줄인 여행의 일정을 찾고 둘째 날로 옮긴다', (tester) async {
    final server =
        _Server()
          ..schedule = true
          ..tripEnd = '2026-09-03'
          ..scheduleDay = '2026-09-03';
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => TripWorkspaceScreen(tripId: _trip),
        ),
        GoRoute(
          path: '/trips/:id/schedule/reorder',
          builder:
              (_, state) => ScheduleReorderScreen(
                tripId: state.pathParameters['id']!,
                tripStartDate: state.uri.queryParameters['startDate']!,
                tripEndDate: state.uri.queryParameters['endDate']!,
              ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await http.runWithClient(() async {
      final c = await server.mount(
        tester,
        router: router,
        today: DateTime(2026, 9, 3),
      );
      await _tab(tester, '일정');
      await tester.pumpAndSettle();
      expect(find.text('산책'), findsOneWidget);
      expect(find.text('기간 밖'), findsNothing);
      server.tripEnd = '2026-09-02';
      await c
          .read(currentUserTripWorkspaceProvider(_trip).notifier)
          .loadWorkspace(_trip);
      await tester.pumpAndSettle();
      expect(find.text('산책'), findsNothing);
      expect(find.text('기간 밖'), findsOneWidget);
      await tester.tap(find.text('기간 밖'));
      await tester.pumpAndSettle();
      expect(find.text('산책'), findsOneWidget);
      expect(find.textContaining('2026.09.03'), findsOneWidget);
      await _snap(tester, 'outside');
      await tester.tap(find.text('순서 변경'));
      await tester.pumpAndSettle();
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .onReorder(3, 2);
      await tester.pumpAndSettle();
      expect(server.count('move_trip_schedule'), 1);
      expect(server.scheduleDay, '2026-09-02');
      await tester.tap(find.text('완료'));
      await tester.pumpAndSettle();
      expect(find.text('기간 밖'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(ScheduleDateSelector),
          matching: find.text('2'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('산책'), findsOneWidget);
    }, () => server.transport);
  });

  testWidgets('기간 밖: 날짜 미정은 분리하고 여행 전 날짜도 찾는다', (tester) async {
    final server =
        _Server()
          ..schedule = true
          ..scheduleDay = null;
    await http.runWithClient(() async {
      final c = await server.mount(tester);
      await _tab(tester, '일정');
      await tester.pumpAndSettle();
      expect(find.text('기간 밖'), findsNothing);
      expect(find.text('날짜 미정'), findsOneWidget);
      server.scheduleDay = '2026-08-31';
      await c
          .read(currentUserTripWorkspaceProvider(_trip).notifier)
          .refreshSections({WorkspaceSection.schedules});
      await tester.pumpAndSettle();
      expect(find.text('날짜 미정'), findsNothing);
      expect(find.text('기간 밖'), findsOneWidget);
      await tester.tap(find.text('기간 밖'));
      await tester.pumpAndSettle();
      expect(find.text('산책'), findsOneWidget);
    }, () => server.transport);
  });

  testWidgets('cold-warm-tabs', (tester) async {
    final server = _Server();
    await http.runWithClient(() async {
      final c = await server.mount(tester);
      debugPrint('cold ${server.calls} ${server.unexpected}');
      expect(find.byType(TripScheduleTab, skipOffstage: false), findsNothing);
      expect(find.byType(TripExpensesTab, skipOffstage: false), findsNothing);
      expect(find.byType(TripShoppingTab, skipOffstage: false), findsNothing);
      expect(find.text('회비 미입금'), findsNothing);
      expect(server.calls, {
        for (final key in [
          'trips',
          'trip_members',
          'list_trip_member_displays',
          'places',
          'schedules',
          'schedule_votes',
          'profiles',
          'trip_stops',
          'list_curated_destination_countries',
          'forecast',
          'fx',
          'personal_itinerary_preferences',
          // 마친 여행의 홈은 사진을 보여 준다.
          'photos',
        ])
          key: 1,
      });
      expect(c.read(_dashboard).weatherForecasts, hasLength(2));
      await _tab(tester, '일정');
      debugPrint('schedule ${server.calls}');
      expect(
        find.byType(GlobalItineraryScreen, skipOffstage: false),
        findsNothing,
      );
      expect(server.count('photos'), 1);
      expect(server.count('schedules'), 1);
      expect(server.count('trip_stops'), 1);
      await tester.tap(
        find.descendant(
          of: find.byType(ScheduleDateSelector),
          matching: find.text('2'),
        ),
      );
      await tester.pump();
      await _tab(tester, '경비');
      debugPrint('expenses ${server.calls}');
      expect(server.count('trip_settlement_snapshot'), 1);
      expect(server.count('trip_expense_page'), 1);
      expect(server.count('photos'), 1);
      expect(server.count('shopping_items'), 0);
      await tester.tap(find.text('정산 전 (0)'));
      await tester.pump();
      await _tab(tester, '사진');
      expect(find.text('공유된 사진 (0장)'), findsOneWidget);
      expect(server.count('photos'), 1);
      await _tab(tester, '위시리스트');
      expect(find.byType(TripShoppingTab), findsOneWidget);
      expect(server.count('shopping_items'), 1);
      final first = Map.of(server.calls);
      await _tab(tester, '일정');
      expect(
        tester
            .widget<ScheduleDateSelector>(find.byType(ScheduleDateSelector))
            .selectedDate,
        '2026-09-02',
      );
      await _tab(tester, '홈');
      await _tab(tester, '사진');
      await _tab(tester, '위시리스트');
      await _tab(tester, '경비');
      expect(find.text('정산 전 경비가 없어요.'), findsOneWidget);
      debugPrint('warm ${server.calls}');
      expect(server.calls, first);
      expect(first, {
        for (final key in [
          'trips',
          'trip_members',
          'list_trip_member_displays',
          'places',
          'schedules',
          'schedule_votes',
          'profiles',
          'trip_stops',
          'list_curated_destination_countries',
          'forecast',
          'fx',
          'personal_itinerary_preferences',
          'trip_settlement_snapshot',
          'currency_catalog',
          'expense_currency_drafts',
          'trip_expense_page',
          'photos',
          'shopping_items',
        ])
          key: 1,
      });
      expect(server.unexpected, isEmpty);
    }, () => server.transport);
  });

  testWidgets('reverse-responses', (tester) async {
    final server = _Server();
    final lateFx = server.hold['fx'] = Completer<void>();
    final lateWeather = server.hold['forecast'] = Completer<void>();
    await http.runWithClient(() async {
      final c = await server.mount(tester);
      server.fail.addAll(['forecast', 'fx', 'photos']);
      server.city = '오사카';
      server.role = 'viewer';
      server.user = 2;
      c.read(_viewer.notifier).state = 2;
      await tester.pump();
      await tester.pump();
      await tester.pump();
      lateFx.complete();
      lateWeather.complete();
      await tester.pump();
      await tester.pump();
      debugPrint('switched ${server.calls}');
      expect(find.text('여행 1'), findsNothing);
      expect(find.text('여행 2'), findsWidgets);
      expect(c.read(_dashboard).cityName, '오사카');
      expect(c.read(_dashboard).currentTemp, isNull);
      expect(c.read(_dashboard).rates, isNull);
      expect(c.read(_dashboard).ratesLoading, isFalse);
      expect(c.read(_dashboard).weatherLoading, isFalse);
      expect(find.text('환율 정보 없음'), findsOneWidget);
      await _tab(tester, '사진');
      expect(find.text('공유된 사진 (0장)'), findsNothing);
      server.fail.clear();
      await tester.tap(find.text('다시 시도'));
      await tester.pump();
      await tester.pump();
      expect(find.text('공유된 사진 (0장)'), findsOneWidget);
      expect(find.byTooltip('사진 추가'), findsNothing);
      // 두 사람의 홈, 사진 탭, 다시 시도에서 한 번씩.
      expect(server.count('photos'), 4);
      expect(server.count('profiles'), 2);
      expect(server.count('trip_stops'), 2);
      expect(server.count('fx'), 2);
      expect(server.count('forecast'), 2);
    }, () => server.transport);
  });

  for (final (tab, label) in [
    ('사진', '사진 추가'),
    ('위시리스트', '물건 추가'),
    ('경비', '경비 추가'),
  ]) {
    testWidgets('$tab 계정을 바꾼 첫 화면에 이전 추가 버튼이 남지 않는다', (tester) async {
      final server = _Server();
      await http.runWithClient(() async {
        final c = await server.mount(tester);
        await _tab(tester, tab);
        await tester.pumpAndSettle();
        expect(find.byTooltip(label).hitTestable(), findsOneWidget);
        server.user = 2;
        c.read(_viewer.notifier).state = 2;
        await tester.pump();
        expect(find.byTooltip(label), findsNothing);
        await tester.pumpAndSettle();
        expect(find.byTooltip(label), findsNothing);
      }, () => server.transport);
    });
  }

  testWidgets(
    'switch after visits never opens hidden sections for next viewer',
    (tester) async {
      final server = _Server();
      await http.runWithClient(() async {
        final c = await server.mount(tester);
        await _tab(tester, '일정');
        await _tab(tester, '경비');
        await _tab(tester, '사진');
        final before = Map.of(server.calls);
        server.user = 2;
        c.read(_viewer.notifier).state = 2;
        await tester.pumpAndSettle();
        debugPrint('switched after visits ${server.calls}');
        expect(find.byType(TripScheduleTab, skipOffstage: false), findsNothing);
        expect(find.byType(TripExpensesTab, skipOffstage: false), findsNothing);
        for (final key in [
          'expenses',
          'shopping_items',
          'trip_settlement_snapshot',
        ]) {
          expect(server.calls[key], before[key], reason: key);
        }
        // 사진은 숨은 탭이 아니라 다음 사람의 홈이 읽는다.
        expect(server.calls['photos'], before['photos']! + 1);
        expect(server.count('personal_itinerary_preferences'), 2);
        expect(server.count('trip_stops'), 2);
      }, () => server.transport);
    },
  );

  testWidgets('explicit refresh coalesces; route, profile and lost replies', (
    tester,
  ) async {
    final server = _Server();
    final held = server.hold['fx'] = Completer<void>();
    await http.runWithClient(() async {
      final c = await server.mount(tester);
      final refresh =
          tester
              .widget<RefreshIndicator>(find.byType(RefreshIndicator))
              .onRefresh;
      server.malformed = true;
      await Future.wait([refresh(), refresh()]);
      held.complete();
      await tester.pump();
      await tester.pump();
      debugPrint('explicit ${server.calls}');
      expect(server.calls.values, everyElement(2));
      expect(find.text('환율 정보 없음'), findsOneWidget);
      expect(c.read(_dashboard).weatherUnavailableReason, isNotNull);
      server.malformed = false;
      server.city = '삿포로';
      c.read(tripDestinationRevisionProvider(_trip).notifier).state++;
      await tester.pump();
      await tester.pump();
      expect(c.read(_dashboard).cityName, '삿포로');
      expect(server.count('forecast'), 3);
      expect(server.count('trip_stops'), 3);
      expect(server.count('fx'), 3);
      server.base = 'USD';
      await c.read(profileViewModelProvider.notifier).loadProfile(id(1));
      await tester.pump();
      expect(c.read(_dashboard).userBaseCurrency, 'USD');
      expect(server.count('fx'), 4);
      expect(server.count('forecast'), 3);
      final lost = server.hold['trip_stops'] = Completer<void>();
      c.read(tripDestinationRevisionProvider(_trip).notifier).state++;
      await tester.pump();
      await tester.pump(const Duration(seconds: 16));
      expect(c.read(_dashboard).weatherLoading, isFalse);
      expect(c.read(_dashboard).destinationCurrenciesLoading, isFalse);
      expect(c.read(_dashboard).cityName, isEmpty);
      lost.complete();
      await tester.pump();
      expect(server.count('forecast'), 3);
      expect(c.read(_dashboard).weatherStops, isEmpty);
    }, () => server.transport);
  });

  testWidgets(
    'period edit publishes one shared readback; vote refreshes votes only',
    (tester) async {
      final server = _Server();
      await http.runWithClient(() async {
        final c = await server.mount(tester);
        final route = tripRouteEditorControllerProvider(_trip);
        final sub = c.listen(route, (_, _) {});
        await tester.pump();
        final before = server.count('trip_stops');
        final edited = await c
            .read(route.notifier)
            .edit(
              stop: c.read(route).stops.first,
              startDate: '2026-09-01',
              endDate: '2026-09-01',
              timezone: 'Asia/Tokyo',
              tripBounds: TripDateBounds.parse('2026-09-01', '2026-09-02'),
            );
        await tester.pumpAndSettle();
        expect(edited, isTrue);
        expect(server.count('trip_stops'), before + 1);
        expect(server.count('forecast'), 2);
        expect(
          c.read(_dashboard).weatherStops.first.localEndDate,
          '2026-09-01',
        );
        sub.close();
        final initial = Map.of(server.calls);
        final vm = c.read(tripScheduleViewModelProvider(_trip).notifier);
        await vm.setWishlistVote(scheduleId: id(19), userId: id(1), vote: true);
        await tester.pump();
        expect(server.calls, {...initial, 'schedule_votes': 4});
        final pending = server.hold['schedules'] = Completer<void>();
        final deletion = vm.deleteSchedule(id(19));
        await tester.pump();
        expect(server.hold, isEmpty);
        server.user = 2;
        c.read(_viewer.notifier).state = 2;
        await tester.pumpAndSettle();
        final next = Map.of(server.calls);
        pending.complete();
        await deletion;
        await tester.pump();
        expect(server.calls, next);
        expect(server.count('photos'), 2);
        expect(server.count('trip_expense_page'), 0);
      }, () => server.transport);
    },
  );

  testWidgets('G13 drag isolates mounted tabs in both directions', (
    tester,
  ) async {
    final server =
        _Server()
          ..rows = 5
          ..stops = 1;
    await http.runWithClient(() async {
      final container = await server.mount(tester, size: const Size(390, 650));
      final nested = tester.state<NestedScrollViewState>(
        find.byType(NestedScrollView),
      );
      ScrollPosition position(Type tab) =>
          tester
              .state<ScrollableState>(
                find
                    .descendant(
                      of: find.byType(tab, skipOffstage: false),
                      matching: find.byWidgetPredicate(
                        (w) =>
                            w is Scrollable &&
                            w.axisDirection == AxisDirection.down,
                        skipOffstage: false,
                      ),
                      skipOffstage: false,
                    )
                    .first,
              )
              .position;
      Future<void> visit(String name) async {
        await _tab(tester, name);
        await tester.pump();
      }

      Future<void> drag(Offset from, double delta) async {
        await tester.dragFrom(from, Offset(0, delta));
        await tester.pumpAndSettle();
      }

      await visit('경비');
      await visit('경비');
      expect(find.text('전체 (5)'), findsOneWidget);
      expect(server.count('trip_expense_page'), 1);
      final calls = Map.of(server.calls);
      final outer = nested.outerController.position;
      expect(outer.pixels, 0);
      await drag(const Offset(170, 510), -330);
      expect(outer.pixels, outer.maxScrollExtent);
      expect(outer.pixels, greaterThan(0));
      final expense = position(TripExpensesTab);
      final initial = expense.pixels;
      expect(initial, greaterThan(0));
      expect(expense.extentAfter, greaterThan(130));
      await visit('홈');
      await visit('경비');
      expect(position(TripExpensesTab).pixels, initial);
      await visit('홈');
      final home = position(TripDashboardTab);
      final homeStart = home.pixels;
      await _snap(tester, '390-short-pinned-home');
      await drag(const Offset(165, 480), -130);
      final homeEnd = home.pixels;
      await _snap(tester, '390-short-scrolled-home');
      debugPrint(
        'G13 home $homeStart->$homeEnd; expenses $initial->'
        '${position(TripExpensesTab).pixels}; attached ${nested.innerController.positions.length}',
      );
      await visit('경비');
      expect(position(TripExpensesTab).pixels, initial);
      expect(homeEnd, greaterThan(homeStart));
      expect(homeEnd, greaterThan(0));
      expect(nested.innerController.positions.single, same(expense));

      await drag(const Offset(170, 385), 50);
      final moved = expense.pixels;
      expect(moved, lessThan(initial));
      expect(moved, greaterThan(0));
      expect(position(TripDashboardTab).pixels, homeEnd);
      await visit('홈');
      expect(nested.innerController.positions.single, same(home));
      expect(home.pixels, homeEnd);
      // 홈으로 옮긴 설정 행을 포함해 안쪽을 되감고 헤더를 조금 펼친다.
      await drag(const Offset(165, 375), homeEnd + 40);
      expect(outer.pixels, lessThan(outer.maxScrollExtent));
      expect(home.pixels, 0);
      expect(expense.pixels, moved);
      await drag(const Offset(165, 480), -130);
      expect(outer.pixels, outer.maxScrollExtent);
      await visit('경비');
      expect(position(TripExpensesTab).pixels, moved);
      await tester.tap(find.text('정산 전 (5)'));
      await tester.pumpAndSettle();
      final filters = expensesListViewModelProvider(_trip);
      expect(container.read(filters).filter, ExpensesListFilter.outstanding);
      expect(
        nested.innerController.positions.single,
        same(position(TripExpensesTab)),
      );
      await visit('홈');
      await visit('경비');
      expect(container.read(filters).filter, ExpensesListFilter.outstanding);
      await tester.tap(find.text('전체 (5)'));
      await tester.pumpAndSettle();
      expect(container.read(filters).filter, ExpensesListFilter.all);
      expect(position(TripExpensesTab).pixels, moved);
      debugPrint(
        'G13 expenses $initial->$moved; hidden home $homeEnd; '
        'header ${outer.pixels}; requests ${server.calls}',
      );
      expect(server.calls, calls);
      expect(server.unexpected, isEmpty);
    }, () => server.transport);
  });

  testWidgets(
    'G13 only the selected schedule, shopping or photo list owns the header',
    (tester) async {
      final server =
          _Server()
            ..schedule = true
            ..gifts = 20;
      await http.runWithClient(() async {
        await server.mount(tester);
        final nested = tester.state<NestedScrollViewState>(
          find.byType(NestedScrollView),
        );
        ScrollPosition active() => nested.innerController.positions.single;
        await _tab(tester, '일정');
        await tester.pumpAndSettle();
        expect(find.text('산책'), findsOneWidget);
        final daily = active();
        await tester.tap(find.text('도시별'));
        await tester.pumpAndSettle();
        expect(find.text('여행 전체 흐름'), findsOneWidget);
        final city = active();
        expect(city, isNot(same(daily)));
        await _tab(tester, '위시리스트');
        await tester.pumpAndSettle();
        expect(find.text('선물 0'), findsOneWidget);
        final shopping = active();
        await tester.dragFrom(const Offset(170, 610), const Offset(0, -400));
        await tester.pumpAndSettle();
        final offset = shopping.pixels;
        expect(offset, greaterThan(0));
        await _tab(tester, '사진');
        await tester.pumpAndSettle();
        expect(find.text('공유된 사진 (0장)'), findsOneWidget);
        expect(active(), isNot(same(shopping)));
        final calls = Map.of(server.calls);
        await tester.dragFrom(const Offset(160, 480), const Offset(0, 100));
        await tester.pumpAndSettle();
        expect(shopping.pixels, offset);
        await _tab(tester, '일정');
        expect(active(), same(city));
        await _tab(tester, '위시리스트');
        expect(active(), same(shopping));
        expect(shopping.pixels, offset);
        expect(server.calls, calls);
        expect(server.count('photos'), 1);
        expect(server.count('shopping_items'), 1);
        expect(server.unexpected, isEmpty);
      }, () => server.transport);
    },
  );

  testWidgets('first page is not the whole trip; filter and refresh read all', (
    tester,
  ) async {
    final server = _Server()..rows = 101;
    await http.runWithClient(() async {
      final c = await server.mount(tester);
      await _tab(tester, '경비');
      final provider = settlementProvider(_trip);
      // The real PostgREST client decodes >10 KB on its own isolate. Yield
      // the host event loop until publication rather than guessing a delay.
      Future<void> published() async {
        final clock = Stopwatch()..start();
        while (c.read(provider).isLoading) {
          if (clock.elapsed > const Duration(seconds: 5)) {
            fail('page did not publish: ${server.calls}');
          }
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump();
        }
        await tester.pump();
      }

      await published();
      expect(c.read(provider).requireValue.rows, hasLength(100));
      expect(find.text('전체 (101)'), findsOneWidget);
      expect(find.text('정산 전 (100)'), findsNothing);
      expect(server.count('trip_expense_page'), 1);
      await tester.tap(
        find.descendant(of: find.byType(ListView), matching: find.text('정산 전')),
      );
      await tester.pump();
      await tester.pump();
      final read = c.read(provider).requireValue;
      expect(read.rows, hasLength(101));
      expect(read.byExpenseId[id(201)], isNotNull);
      expect(read.current, isTrue);
      expect(server.count('trip_expense_page'), 2);
      final scroll =
          find
              .descendant(
                of: find.byType(TripExpensesTab),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                ),
              )
              .first;
      final position = tester.state<ScrollableState>(scroll).position;
      position.jumpTo(310);
      await tester.pumpAndSettle();
      final offset = position.pixels;
      expect(offset, greaterThan(0));
      await _tab(tester, '홈');
      await _tab(tester, '경비');
      expect(tester.state<ScrollableState>(scroll).position.pixels, offset);
      expect(server.count('trip_expense_page'), 2);
      final vm = c.read(currentUserTripWorkspaceProvider(_trip).notifier);
      final updated = vm.refreshSections({
        WorkspaceSection.expenses,
      }, afterWrite: true);
      await tester.pump();
      await published();
      await updated;
      expect(read.current, isFalse);
      expect(c.read(provider).requireValue.rows, hasLength(101));
      expect(server.count('trip_expense_page'), 4);
      expect(server.count('profiles'), 1);
      expect(server.count('fx'), 1);
      expect(server.count('forecast'), 1);
      expect(server.count('photos'), 1);
      expect(server.count('shopping_items'), 0);
    }, () => server.transport);
  });

  for (final action in ['메모', '장소 유지', '장소 해제', '링크 추가', '링크 삭제']) {
    testWidgets('일정 편집 요청: $action', (tester) async {
      final server =
          _Server()
            ..schedule = true
            ..linked = action.startsWith('장소')
            ..description = jsonEncode({
              'category': 'restaurant',
              'memo': '예약',
              'links': [
                {
                  'url': 'https://example.invalid/menu',
                  'type': 'blog',
                  'comment': '메뉴',
                },
              ],
            });
      await http.runWithClient(() async {
        await server.mount(tester);
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(
              MaterialPageRoute<void>(
                builder:
                    (_) => TripScheduleDetailScreen(
                      tripId: _trip,
                      scheduleId: id(19),
                    ),
              ),
            );
        await tester.pumpAndSettle();
        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        if (action == '링크 추가') {
          await tap(find.text('+ 추가').first);
          await tester.enterText(
            find.byType(TextField).first,
            'https://example.invalid/map',
          );
          await tap(find.text('추가 완료'));
        } else if (action == '링크 삭제') {
          await tap(
            find.widgetWithIcon(IconButton, Icons.delete_outline_rounded).last,
          );
        } else {
          await tap(find.byIcon(Icons.edit_rounded).first);
          await tester.enterText(find.byType(TextField).at(1), '예약 변경');
          if (action == '장소 해제') {
            await tap(find.text('우에노 공원').last);
            await tap(find.text('선택 안 함').last);
          }
          await tap(find.text('저장하기'));
        }
        final patch = server.schedulePatches.single;
        if (action == '장소 해제') {
          expect(patch, containsPair('place_id', null));
        } else {
          expect(patch, isNot(contains('place_id')));
        }
        final saved = jsonDecode(patch['description'] as String);
        expect(saved['category'], 'restaurant');
        expect(saved['memo'], action.startsWith('링크') ? '예약' : '예약 변경');
        expect(
          saved['links'],
          hasLength(switch (action) {
            '링크 추가' => 2,
            '링크 삭제' => 0,
            _ => 1,
          }),
        );
      }, () => server.transport);
    });
  }

  testWidgets('schedule detail and photo tab share empty read', (tester) async {
    final server = _Server()..schedule = true;
    final hold = server.hold['photos'] = Completer<void>();
    await http.runWithClient(() async {
      await server.mount(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(
        MaterialPageRoute<void>(
          builder:
              (_) =>
                  TripScheduleDetailScreen(tripId: _trip, scheduleId: id(19)),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(server.count('photos'), 1);
      expect(find.text('일정 사진첩'), findsNothing);
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.text('산책'), findsWidgets);
      nav.pop();
      await tester.pumpAndSettle();
      await _tab(tester, '사진');
      expect(find.text('공유된 사진 (0장)'), findsOneWidget);
      expect(server.count('photos'), 1);
      expect(server.count('schedules'), 1);
      expect(server.count('trip_expense_page'), 1);
      expect(server.count('shopping_items'), 0);
    }, () => server.transport);
  });

  for (final width in [320, 768]) {
    for (final dark in [true, false]) {
      final name = '$width-${dark ? "dark" : "light"}';
      testWidgets('Korean workspace $name', (tester) async {
        final server = _Server();
        // 홈이 사진을 먼저 읽으므로 처음부터 실패하게 둔다.
        server.fail.add('photos');
        await http.runWithClient(() async {
          await server.mount(
            tester,
            dark: dark,
            size: width == 320 ? const Size(320, 640) : const Size(768, 1024),
          );
          await tester.pumpAndSettle();
          expect(find.text('여행 1'), findsWidgets);
          await _snap(tester, '$name-home');
          expect(
            find.text('사진 다시 불러오기', skipOffstage: false),
            findsOneWidget,
          );
          await _tab(tester, '사진');
          await tester.pumpAndSettle();
          expect(find.text('사진을 불러오지 못했어요.'), findsOneWidget);
          await _snap(tester, '$name-error');
          server.fail.clear();
          await tester.tap(find.text('다시 시도'));
          await tester.pumpAndSettle();
          expect(find.text('공유된 사진 (0장)'), findsOneWidget);
          await _snap(tester, '$name-empty');
        }, () => server.transport);
      });
    }
  }
}
