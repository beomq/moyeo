import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart' show ItineraryRepository;
import 'package:moyeo/presentation/global_itinerary/contextual_place_search_controller.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';
import 'package:moyeo/presentation/global_itinerary/partial_attendance_controller.dart';
import 'package:moyeo/presentation/global_itinerary/screens/global_itinerary_screen.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/contextual_place_search_sheet.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/schedule_context_editor.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../support/golden_fonts.dart';
import '../../support/lost_answer_server.dart';

void main() {
  setUpAll(loadGoldenFonts);

  for (final lost in ['places', 'schedules']) {
    for (final next in ['같은 장소', '창을 다시 열어 같은 장소', '다른 장소']) {
      testWidgets('$lost 답을 잃은 뒤 $next를 선택한다', (tester) async {
        final same = next != '다른 장소';
        final server = LostAnswerServer(cut: [lost]);
        final client = (await tester.runAsync(() => server.signedIn('me')))!;
        addTearDown(client.dispose);
        await _openCity(tester, 'owner', writer: ItineraryRepository(client: client));
        await _search(tester);
        await tester.tap(find.text('이 구간에 선택'));
        await tester.pumpAndSettle();
        expect(server.rows(lost), hasLength(1));
        expect(find.textContaining('저장하지 못했어요'), findsWidgets);
        if (next == '창을 다시 열어 같은 장소') {
          Navigator.pop(tester.element(find.byType(ContextualPlaceSearchSheet)));
          await tester.pumpAndSettle();
          expect(find.byType(ContextualPlaceSearchSheet), findsNothing);
          await _search(tester);
        }
        if (same) {
          await tester.tap(find.text('이 구간에 선택'));
        } else {
          await tester.ensureVisible(find.text('미배정 저장 검토'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('미배정 저장 검토').hitTestable());
          await tester.pumpAndSettle();
          await tester.tap(find.text('미배정으로 저장'));
        }
        await tester.pumpAndSettle();
        final saved = server.rows('schedules').last;
        expect(server.rows('places'), hasLength(same ? 1 : 2));
        expect(saved['place_id'], server.rows('places').last['id']);
        expect(server.rows('schedules'), hasLength(same || lost == 'places' ? 1 : 2));
        expect(find.byType(ContextualPlaceSearchSheet), findsNothing);
        expect(find.text(same ? '두오모 성당' : '로마 광장'), findsOneWidget);
      });
    }
  }

  test('답을 잃은 후보와 장소를 지운 뒤에도 같은 장소를 다시 담는다', () async {
    final server = LostAnswerServer(cut: ['schedules']);
    final client = await server.signedIn('me');
    addTearDown(client.dispose);
    final container = ProviderContainer(
      overrides: [
        globalItineraryGatewayProvider.overrideWithValue(_gateway(
          stops: const [],
          schedules: const [],
          writer: ItineraryRepository(client: client),
        )),
        currentUserProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(globalItineraryControllerProvider('trip').notifier);
    await notifier.load();
    Future<Result<void, Exception>> add() => notifier.addWishlistPlace(
      notifier.wishlistDraft(
        title: '두오모 성당',
        place: _placeResult('두오모 성당', cityId: 'city-milan'),
        stopId: null,
      ));

    expect(await add(), isA<Failure<void, Exception>>());
    server.rows('schedules').clear();
    server.rows('places').clear();

    expect(await add(), isA<Success<void, Exception>>());
    expect(server.rows('schedules').single['place_id'],
        server.rows('places').single['id']);
  });

  for (final status in ['wishlist', 'confirmed']) {
    test('답을 잃은 후보가 목록에 $status로 보인 뒤 같은 장소를 고른다', () async {
      final server = LostAnswerServer(cut: ['schedules']);
      final client = await server.signedIn('me');
      addTearDown(client.dispose);
      final shown = <GlobalSchedule>[];
      final container = ProviderContainer(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(_gateway(
            stops: const [],
            schedules: shown,
            writer: ItineraryRepository(client: client),
          )),
          currentUserProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(globalItineraryControllerProvider('trip').notifier);
      Future<Result<void, Exception>> add() => notifier.addWishlistPlace(
        notifier.wishlistDraft(title: '직접 쓴 곳', place: null, stopId: null));

      expect(await add(), isA<Failure<void, Exception>>());
      final first = server.rows('schedules').single['id'] as String;
      shown.add(_schedule(id: first, title: '직접 쓴 곳', status: status));
      await notifier.load();
      // 후보로 남아 있으면 그것이고, 이미 일정이 됐으면 새 후보를 만든다.
      expect(await add(), isA<Success<void, Exception>>());
      expect(server.rows('schedules'), hasLength(status == 'wishlist' ? 1 : 2));
      // 저장된 것을 안 다음에는 일부러 더하는 것이다.
      expect(await add(), isA<Success<void, Exception>>());
      expect(server.rows('schedules'), hasLength(status == 'wishlist' ? 2 : 3));
    });
  }

  testWidgets('다시 로그인한 뒤에는 앞 세션의 후보를 다시 보내지 않는다', (tester) async {
    final viewer = StateProvider((_) =>
        const WorkspaceViewerIdentity(userId: 'me', generation: 1));
    final writes = <String?>[];
    await _openCity(
      tester,
      'owner',
      viewer: viewer,
      onCreate: (place, _, _) => writes.add(place),
      acceptWrite: () async => false,
    );
    await _search(tester);
    await tester.tap(find.text('이 구간에 선택'));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(tester.element(find.byType(TripScheduleTab)));
    scope.read(viewer.notifier).state =
        const WorkspaceViewerIdentity(userId: 'me', generation: 2);
    await tester.pump();
    await tester.tap(find.text('이 구간에 선택'));
    await tester.pumpAndSettle();
    expect(writes, ['place']);
    expect(find.byType(ContextualPlaceSearchSheet), findsOneWidget);
  });

  for (final changeScope in [true, false]) {
    for (final accepted in [true, false]) {
      final action = changeScope ? '전역 검색' : '검색 화살표';
      testWidgets('후보 저장 중 $action: ${accepted ? '완료' : '실패 후 재시도'}', (tester) async {
        final reply = Completer<bool>();
        final writes = <(String?, String?, String)>[];
        await _openCity(
          tester,
          'editor',
          onCreate: (place, stop, status) => writes.add((place, stop, status)),
          acceptWrite: () async => writes.length > 1 || await reply.future,
        );
        await _search(tester);
        final sheet = find.byType(ContextualPlaceSearchSheet);
        final select = find.text('이 구간에 선택');
        await tester.tap(select);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(writes, [('place', 'milan', 'wishlist')]);
        await tester.tap(
          changeScope ? find.text('전역 검색') : find.byTooltip('검색'),
        );
        await tester.pumpAndSettle();
        reply.complete(accepted);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 10));
        expect(writes, hasLength(1));
        if (!accepted) {
          expect(sheet, findsOneWidget);
          expect(
            find.textContaining('저장하지 못했어요').hitTestable(),
            findsOneWidget,
          );
          await tester.tap(select);
          await tester.pumpAndSettle();
          expect(writes, [
            ('place', 'milan', 'wishlist'),
            ('place', 'milan', 'wishlist'),
          ]);
        }
        expect(sheet, findsNothing);
        expect(find.text('두오모 성당'), findsOneWidget);
      });
    }
  }

  for (final role in ['owner', 'editor']) {
    testWidgets('도시별: 수락한 $role 멤버가 기존 후보를 같은 ID로 확정한다', (tester) async {
      final changes = <(String, String)>[];
      await _openCity(
        tester,
        role,
        onSave: (id, status) => changes.add((id, status)),
      );
      expect(find.byTooltip('일정 편집'), findsOneWidget);
      await tester.tap(find.byTooltip('일정으로 확정'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('확정 완료'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('확정 완료'));
      await tester.pumpAndSettle();
      expect(changes, [('lake', 'confirmed')]);
      expect(find.byType(ScheduleContextEditor), findsNothing);
      expect(find.byTooltip('일정으로 확정'), findsNothing);
    });
  }

  for (final (role, status, id) in [
    ('viewer', 'accepted', 'me'),
    ('editor', 'pending', 'me'),
    ('owner', 'accepted', 'other'),
  ]) {
    testWidgets('도시별: $role/$status/$id는 검색만 하고 저장할 수 없다', (tester) async {
      await _openCity(tester, role, status: status, memberId: id);
      expect(find.byTooltip('일정 편집'), findsNothing);
      expect(find.byTooltip('일정으로 확정'), findsNothing);
      await _search(tester);
      expect(find.text('두오모 성당'), findsOneWidget);
      expect(find.text('이 구간에 선택'), findsNothing);
      expect(find.text('미배정 저장 검토'), findsNothing);
      expect(find.text('직접 입력한 이름으로 미배정 저장'), findsNothing);
    });
  }

  for (final assigned in [true, false]) {
    final label = assigned ? '이 구간에 선택' : '미배정 저장 검토';
    testWidgets('도시별: $label 후 장소에 연결된 후보가 목록에 남는다', (tester) async {
      final saved = <(String?, String?, String)>[];
      await _openCity(
        tester,
        assigned ? 'owner' : 'editor',
        onCreate: (place, stop, status) => saved.add((place, stop, status)),
      );
      await _search(tester);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      if (!assigned) {
        expect(saved, isEmpty);
        await tester.tap(find.text('미배정으로 저장'));
        await tester.pumpAndSettle();
      }
      expect(saved, [('place', assigned ? 'milan' : null, 'wishlist')]);
      expect(find.byType(ContextualPlaceSearchSheet), findsNothing);
      expect(find.text(assigned ? '두오모 성당' : '로마 광장'), findsOneWidget);
    });
  }

  testWidgets('도시별: 검색 중 열람자로 바뀌면 열어 둔 창에서도 저장하지 않는다', (tester) async {
    final saved = <String?>[];
    await _openCity(
      tester,
      'editor',
      onCreate: (place, _, _) => saved.add(place),
    );
    await _search(tester);
    _loseAccess(tester);
    await tester.pump();
    await tester.tap(find.text('이 구간에 선택'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(find.byType(ContextualPlaceSearchSheet), findsOneWidget);
  });

  testWidgets('도시별: 편집 중 열람자로 바뀌면 확정하지 않는다', (tester) async {
    final changes = <String>[];
    await _openCity(tester, 'owner', onSave: (id, _) => changes.add(id));
    await tester.tap(find.byTooltip('일정으로 확정'));
    await tester.pumpAndSettle();
    _loseAccess(tester);
    await tester.pump();
    await tester.ensureVisible(find.text('확정 완료'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('확정 완료'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('종류를 한국어로 골라도 저장된 분류 코드로 거른다', (tester) async {
    final gateway = _gateway(
      stops: [_stop('milan', 0, '밀라노')],
      schedules: [
        for (final (title, code) in [
          ('대성당', 'landmark'),
          ('점심', 'restaurant'),
          ('시장', 'shopping'),
          ('기차역', 'transport'),
        ])
          _schedule(id: code, title: title, stopId: 'milan', category: code),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const GlobalItineraryScreen(tripId: 'trip'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final filter = find.byKey(const Key('global-itinerary-category-filter'));
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('itinerary-option-restaurant')));
    await tester.pumpAndSettle();
    expect(find.text('점심'), findsOneWidget);
    expect(find.text('대성당'), findsNothing);
    expect(find.text('음식점'), findsOneWidget);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('관광지'), findsOneWidget);
    expect(find.text('교통'), findsOneWidget);
    expect(find.text('쇼핑'), findsOneWidget);
  });

  testWidgets('renders undated, all-day, and one cross-stop movement once', (
    tester,
  ) async {
    final gateway = _gateway(
      stops: [_stop('zurich', 0, '취리히'), _stop('milan', 1, '밀라노')],
      schedules: [
        _schedule(
          id: 'all-day',
          title: '박물관',
          date: '2026-06-04',
          stopId: 'milan',
        ),
        _schedule(id: 'undated', title: '날짜 없는 후보', status: 'wishlist'),
        _schedule(
          id: 'transfer',
          title: '취리히에서 밀라노 이동',
          date: '2026-06-04',
          time: '13:10',
          departure: 'zurich',
          arrival: 'milan',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const GlobalItineraryScreen(tripId: 'trip'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('날짜 미정'), findsWidgets);
    expect(find.text('밀라노 · 종일'), findsOneWidget);
    expect(find.text('취리히에서 밀라노 이동'), findsOneWidget);
    expect(find.text('전체 일정'), findsWidgets);
    expect(find.text('모든 종류'), findsOneWidget);
  });

  GlobalItineraryGateway goldenGateway() {
    return _gateway(
      stops: [_stop('zurich', 0, '취리히'), _stop('milan', 1, '밀라노')],
      schedules: [
        _schedule(
          id: 'all-day',
          title: '두오모와 오래 걷는 일정 이름',
          date: '2026-06-04',
          stopId: 'milan',
        ),
        _schedule(
          id: 'transfer',
          title: '취리히에서 밀라노 이동',
          date: '2026-06-04',
          time: '13:10',
          departure: 'zurich',
          arrival: 'milan',
        ),
        _schedule(id: 'undated', title: '날짜 미정 후보', status: 'wishlist'),
      ],
    );
  }

  testWidgets('접은 화면에서 전체 일정 목록이 시계 아래까지 뻗지 않는다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(466, 678);
    tester.view.padding = tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
    tester.platformDispatcher.textScaleFactorTestValue = 1.2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(overrides:[
      globalItineraryGatewayProvider.overrideWithValue(goldenGateway()),
      currentUserProvider.overrideWithValue(null),
    ],child:MaterialApp(theme:lightTheme,home:const GlobalItineraryScreen(tripId:'trip'))));
    await tester.pumpAndSettle();
    expect(find.text('두오모와 오래 걷는 일정 이름'), findsOneWidget);
    final list=find.ancestor(of:find.text('두오모와 오래 걷는 일정 이름'),matching:find.byType(ListView));
    expect(tester.getTopRight(list).dx,lessThanOrEqualTo(382));
  });

  for (final variant in const [
    (320.0, Brightness.light, '320_light'),
    (390.0, Brightness.dark, '390_dark'),
    (430.0, Brightness.light, '430_light'),
  ]) {
    testWidgets('renders global itinerary at ${variant.$3}', (tester) async {
      final gateway = goldenGateway();
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(variant.$1, 844);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalItineraryGatewayProvider.overrideWithValue(gateway),
            currentUserProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: lightTheme,
            darkTheme: darkTheme,
            themeMode:
                variant.$2 == Brightness.dark
                    ? ThemeMode.dark
                    : ThemeMode.light,
            home: const GlobalItineraryScreen(tripId: 'trip'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('두오모와 오래 걷는 일정 이름'), findsOneWidget);
      expect(find.text('날짜 미정 후보'), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(GlobalItineraryScreen),
        matchesGoldenFile('goldens/global_itinerary_${variant.$3}.png'),
      );
    });
  }

  testWidgets(
    'context editor preserves an undated schedule without an instant',
    (tester) async {
      ScheduleContextValue? saved;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: ScheduleContextEditor(
                schedule: _schedule(
                  id: 'undated',
                  title: '후보',
                  stopId: 'milan',
                ),
                stops: [_stop('milan', 0, '밀라노')],
                onSave: (value) => saved = value,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('변경 저장'));
      await tester.pump();

      expect(saved, isNotNull);
      expect(saved!.localStartDate, isNull);
      expect(saved!.localStartTime, isNull);
      expect(saved!.timezone, 'Europe/Rome');
      expect(saved!.localEndDate, isNull);
      expect(saved!.localEndTime, isNull);
      expect(saved!.endTimezone, 'Europe/Rome');
    },
  );

  testWidgets('category and schedule stop selectors use bottom sheets', (
    tester,
  ) async {
    final gateway = _gateway(
      stops: [_stop('zurich', 0, '취리히'), _stop('milan', 1, '밀라노')],
      schedules: [_schedule(id: 'museum', title: '박물관', stopId: 'zurich')],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const GlobalItineraryScreen(tripId: 'trip'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PopupMenuButton<String>), findsNothing);
    await tester.tap(find.byKey(const Key('global-itinerary-category-filter')));
    await tester.pumpAndSettle();
    expect(find.text('장소 종류 선택'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('itinerary-option-관광')));
    await tester.pumpAndSettle();
    expect(find.text('관광'), findsWidgets);

    ScheduleContextValue? saved;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: ScheduleContextEditor(
              schedule: _schedule(
                id: 'stop-select',
                title: '장소',
                stopId: 'zurich',
              ),
              stops: [_stop('zurich', 0, '취리히'), _stop('milan', 1, '밀라노')],
              onSave: (value) => saved = value,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('schedule-context-일정 구간')));
    await tester.pumpAndSettle();
    expect(find.text('일정 구간 선택'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('itinerary-option-milan')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('변경 저장'));
    await tester.pump();

    expect(saved?.stopId, 'milan');
    expect(saved?.timezone, 'Europe/Rome');
  });

  testWidgets(
    'context editor preserves departure and arrival zones while undated',
    (tester) async {
      ScheduleContextValue? saved;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: ScheduleContextEditor(
                schedule: _schedule(
                  id: 'movement',
                  title: '이동',
                  departure: 'zurich',
                  arrival: 'milan',
                ),
                stops: [_stop('zurich', 0, '취리히'), _stop('milan', 1, '밀라노')],
                onSave: (value) => saved = value,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('변경 저장'));
      await tester.pump();

      expect(saved, isNotNull);
      expect(saved!.localStartDate, isNull);
      expect(saved!.localStartTime, isNull);
      expect(saved!.timezone, 'Europe/Zurich');
      expect(saved!.localEndDate, isNull);
      expect(saved!.localEndTime, isNull);
      expect(saved!.endTimezone, 'Europe/Rome');
    },
  );

  testWidgets('search retains Stop context and makes global search explicit', (
    tester,
  ) async {
    final contexts = <GoogleSearchContext>[];
    final gateway = _gateway(
      stops: [_stop('milan', 0, '밀라노')],
      schedules: const [],
      onSearch: (context) {
        contexts.add(context);
        return const Result.success(<GooglePlaceSearchResult>[]);
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: ContextualPlaceSearchSheet(
              tripId: 'trip',
              stops: [_stop('milan', 0, '밀라노')],
            ),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('contextual-place-query')),
      '두오모',
    );
    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('전역 검색'));
    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();

    expect(contexts, hasLength(2));
    expect(contexts.first.tripId, 'trip');
    expect(contexts.first.stopId, 'milan');
    expect(contexts.first.cityId, 'city-milan');
    expect(contexts.last.tripId, 'trip');
    expect(contexts.last.stopId, isNull);
    expect(contexts.last.cityId, isNull);
  });

  test(
    'manual wishlist save retains caller UUID and stays safely unassigned',
    () async {
      final gateway = _gateway(
        stops: [_stop('milan', 0, '밀라노')],
        schedules: const [],
      );
      final container = ProviderContainer(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(
        globalItineraryControllerProvider('trip').notifier,
      );
      await notifier.load();

      final result = await notifier.addWishlistPlace(WishlistDraft(
        scheduleId: 'caller-retained-id',
        place: null,
        title: '직접 입력 장소',
        stopId: null,
      ));

      expect(result, isA<Success<void, Exception>>());
      final saved =
          container
              .read(globalItineraryControllerProvider('trip'))
              .schedules
              .single;
      expect(saved.id, 'caller-retained-id');
      expect(saved.stopId, isNull);
      expect(saved.localStartDate, isNull);
      expect(saved.localStartTime, isNull);
      expect(saved.timezone, isNull);
    },
  );

  test(
    'global place save forwards null destination and explicit zero coordinates',
    () async {
      String? destination = 'not-called';
      double? latitude;
      double? longitude;
      final gateway = _gateway(
        stops: [_stop('milan', 0, '밀라노')],
        schedules: const [],
        onPlaceCreate: (lat, lng, destinationId) {
          latitude = lat;
          longitude = lng;
          destination = destinationId;
        },
      );
      final container = ProviderContainer(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(
        globalItineraryControllerProvider('trip').notifier,
      );
      await notifier.load();

      final result = await notifier.addWishlistPlace(WishlistDraft(
        scheduleId: 'global-result-id',
        place: const GooglePlaceSearchResult(
          name: 'Null Island marker',
          address: 'Explicit provider result',
          latitude: 0,
          longitude: 0,
          category: 'landmark',
          coverImage: '',
          photoName: null,
          photoUrl: null,
          provider: 'google',
          providerPlaceId: 'provider-place',
          countryIso2: null,
          admin1Name: null,
          cityName: null,
          searchContext: null,
        ),
        title: 'Null Island marker',
        stopId: null,
      ));

      expect(result, isA<Success<void, Exception>>());
      expect(destination, isNull);
      expect(latitude, 0);
      expect(longitude, 0);
    },
  );

  test(
    'search ignores an older response after a newer scope request',
    () async {
      final requests =
          <Completer<Result<List<GooglePlaceSearchResult>, Exception>>>[];
      final gateway = _gateway(
        stops: [_stop('milan', 0, '밀라노')],
        schedules: const [],
        onSearch: (_) {
          final request =
              Completer<Result<List<GooglePlaceSearchResult>, Exception>>();
          requests.add(request);
          return request.future;
        },
      );
      final container = ProviderContainer(
        overrides: [
          globalItineraryGatewayProvider.overrideWithValue(gateway),
          currentUserProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      final args = ContextualPlaceSearchArgs(
        tripId: 'trip',
        stops: [_stop('milan', 0, '밀라노')],
      );
      final provider = contextualPlaceSearchControllerProvider(args);
      final subscription = container.listen(provider, (_, __) {});
      addTearDown(subscription.close);
      final notifier = container.read(provider.notifier);

      final older = notifier.search('older');
      expect(requests, hasLength(1));
      final newer = notifier.search('newer');
      expect(requests, hasLength(2));
      requests[1].complete(Result.success([_placeResult('newer')]));
      await newer;
      requests[0].complete(Result.success([_placeResult('older')]));
      await older;

      expect(
        container
            .read(contextualPlaceSearchControllerProvider(args))
            .results
            .single
            .name,
        'newer',
      );
    },
  );

  test('search state invalidates when the active account changes', () async {
    final account = StateProvider<User?>((_) => null);
    final gateway = _gateway(
      stops: [_stop('milan', 0, '밀라노')],
      schedules: const [],
    );
    final container = ProviderContainer(
      overrides: [
        globalItineraryGatewayProvider.overrideWithValue(gateway),
        currentUserProvider.overrideWith((ref) => ref.watch(account)),
      ],
    );
    addTearDown(container.dispose);
    final args = ContextualPlaceSearchArgs(
      tripId: 'trip',
      stops: [_stop('milan', 0, '밀라노')],
    );
    final provider = contextualPlaceSearchControllerProvider(args);
    final subscription = container.listen(provider, (_, __) {});
    addTearDown(subscription.close);
    container.read(provider.notifier).selectGlobal();
    expect(container.read(provider).global, isTrue);

    container.read(account.notifier).state = const User(
      id: 'next-account',
      appMetadata: <String, dynamic>{},
      userMetadata: <String, dynamic>{},
      aud: 'authenticated',
      createdAt: '2026-09-12T00:00:00Z',
    );
    await container.pump();

    expect(container.read(provider).global, isFalse);
    expect(container.read(provider).stopId, 'milan');
  });

  test('disposed search controller ignores its pending response', () async {
    final request =
        Completer<Result<List<GooglePlaceSearchResult>, Exception>>();
    final gateway = _gateway(
      stops: [_stop('milan', 0, '밀라노')],
      schedules: const [],
      onSearch: (_) => request.future,
    );
    final container = ProviderContainer(
      overrides: [
        globalItineraryGatewayProvider.overrideWithValue(gateway),
        currentUserProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    final args = ContextualPlaceSearchArgs(
      tripId: 'trip',
      stops: [_stop('milan', 0, '밀라노')],
    );
    final provider = contextualPlaceSearchControllerProvider(args);
    final subscription = container.listen(provider, (_, __) {});
    final pending = container.read(provider.notifier).search('pending');

    subscription.close();
    await container.pump();
    request.complete(Result.success([_placeResult('late')]));

    await expectLater(pending, completes);
  });

  test('outside-scope result requires review and saves unassigned', () async {
    String? savedStopId = 'not-saved';
    final gateway = _gateway(
      stops: [_stop('milan', 0, '밀라노')],
      schedules: const [],
    );
    final container = ProviderContainer(
      overrides: [
        globalItineraryGatewayProvider.overrideWithValue(gateway),
        currentUserProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    final args = ContextualPlaceSearchArgs(
      tripId: 'trip',
      stops: [_stop('milan', 0, '밀라노')],
      onPlaceSelected: (place, stopId) async {
        savedStopId = stopId;
        return const Result.success(null);
      },
    );
    final provider = contextualPlaceSearchControllerProvider(args);
    final subscription = container.listen(provider, (_, __) {});
    addTearDown(subscription.close);
    final notifier = container.read(provider.notifier);
    final outside = _placeResult('로마', cityId: 'city-rome');

    expect(await notifier.select(outside), isFalse);
    expect(savedStopId, 'not-saved');
    expect(
      container
          .read(contextualPlaceSearchControllerProvider(args))
          .pendingUnassigned,
      outside,
    );

    expect(await notifier.confirmUnassigned(), isTrue);
    expect(savedStopId, isNull);
  });

  test(
    'personal date overlap is inclusive, multi-city, and skips unknown stops',
    () {
      final stops = [
        _stopWithDates('seoul', 0, '서울', '2026-06-01', '2026-06-04'),
        _stopWithDates('busan', 1, '부산', '2026-06-04', '2026-06-07'),
        _stopWithDates('unknown', 2, '미정', null, null),
      ];

      final inferred = inferPersonalItineraryStops(
        stops: stops,
        startDate: '2026-06-04',
        endDate: '2026-06-04',
        followsTrip: false,
      );

      expect(inferred.map((stop) => stop.id), ['seoul', 'busan']);
    },
  );

  test('personal dates persist by authenticated account and reopen', () async {
    PersonalItineraryPreference? stored;
    var stopWrites = 0;
    var eventWrites = 0;
    final gateway = _gateway(
      stops: [_stop('milan', 0, '밀라노')],
      schedules: const [],
      getPersonalItinerary: (_) async => Result.success(stored),
      savePersonalItinerary: ({
        required tripId,
        required startDate,
        required endDate,
      }) async {
        stored = PersonalItineraryPreference(
          tripId: tripId,
          userId: 'authenticated-self',
          startDate: startDate,
          endDate: endDate,
          updatedAt: 'now',
        );
        return Result.success(stored!);
      },
      setStopAttendance: ({
        required stopId,
        required status,
        required joinLocalDate,
        required joinLocalTime,
        required leaveLocalDate,
        required leaveLocalTime,
        required timezone,
      }) async {
        stopWrites++;
        throw StateError('date preference must not mutate attendance');
      },
      setScheduleAttendance: ({required scheduleId, required status}) async {
        eventWrites++;
        throw StateError('date preference must not mutate event attendance');
      },
    );
    final container = ProviderContainer(
      overrides: [globalItineraryGatewayProvider.overrideWithValue(gateway)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(
      partialAttendanceControllerProvider('trip').notifier,
    );
    await notifier.load();
    notifier.setDateRange(startDate: '2026-06-04', endDate: '2026-06-07');

    final result = await notifier.saveCurrent(
      tripStartDate: '2026-06-01',
      tripEndDate: '2026-06-09',
    );
    await notifier.load();

    expect(result, isA<Success<void, Exception>>());
    expect(stored?.userId, 'authenticated-self');
    expect(notifier.state.startDate, '2026-06-04');
    expect(notifier.state.endDate, '2026-06-07');
    expect(notifier.state.changed, isFalse);
    expect(stopWrites, 0);
    expect(eventWrites, 0);
  });
}

void _loseAccess(WidgetTester tester) {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(TripScheduleTab)),
  );
  final workspace = container.read(
    currentUserTripWorkspaceProvider('trip').notifier,
  );
  (workspace as _CityWorkspace).becomeViewer();
}

class _CityWorkspace extends CurrentUserTripWorkspaceViewModel {
  _CityWorkspace(this.workspace);
  final TripWorkspace workspace;

  @override
  TripWorkspaceState build(String tripId) =>
      TripWorkspaceState.success(workspace);

  void becomeViewer() {
    state = TripWorkspaceState.success(
      workspace.copyWith(
        members: [workspace.members.single.copyWith(role: 'viewer')],
      ),
    );
  }
}

Future<void> _openCity(
  WidgetTester tester,
  String role, {
  String status = 'accepted',
  String memberId = 'me',
  ItineraryRepository? writer,
  StateProvider<WorkspaceViewerIdentity>? viewer,
  void Function(String, String)? onSave,
  void Function(String?, String?, String)? onCreate,
  Future<bool> Function()? acceptWrite,
}) async {
  final workspace = TripWorkspace(
    trip: const Trip(
      id: 'trip',
      title: '이탈리아',
      startDate: '2026-06-04',
      endDate: '2026-06-07',
      description: '',
      baseCurrency: 'KRW',
    ),
    members: [TripMember(id: memberId, name: '하늘', role: role, status: status)],
    places: [],
    schedules: [],
    expenses: [],
    photos: [],
    scheduleVotes: [],
    shoppingItems: [],
  );
  final gateway = _gateway(
    stops: [_stop('milan', 0, '밀라노')],
    writer: writer,
    schedules: [
      _schedule(id: 'museum', title: '미술관 관람', date: '2026-06-04', stopId: 'milan'),
      _schedule(id: 'lake', title: '호수 산책', status: 'wishlist', stopId: 'milan'),
    ],
    onSearch: (_) => Result.success([
      _placeResult('두오모 성당', cityId: 'city-milan'),
      _placeResult('로마 광장', cityId: 'city-rome'),
    ]),
    onSave: onSave,
    onCreate: onCreate,
    acceptWrite: acceptWrite,
  );
  const me = User(
    id: 'me',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: 'now',
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(me),
        if (viewer != null)
          currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
        currentUserTripWorkspaceProvider.overrideWith(
          () => _CityWorkspace(workspace),
        ),
        globalItineraryGatewayProvider.overrideWithValue(gateway),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: Scaffold(body: TripScheduleTab(workspace: workspace)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('도시별'));
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester) async {
  await tester.tap(find.byTooltip('장소 검색'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const Key('contextual-place-query')),
    '두오모',
  );
  await tester.tap(find.byTooltip('검색'));
  await tester.pumpAndSettle();
}

GlobalItineraryGateway _gateway({
  required List<TripStop> stops,
  required List<GlobalSchedule> schedules,
  ItineraryRepository? writer,
  void Function(String, String)? onSave,
  void Function(String?, String?, String)? onCreate,
  Future<bool> Function()? acceptWrite,
  FutureOr<Result<List<GooglePlaceSearchResult>, Exception>> Function(
    GoogleSearchContext context,
  )?
  onSearch,
  Future<Result<PersonalItineraryPreference?, Exception>> Function(String)?
  getPersonalItinerary,
  Future<Result<PersonalItineraryPreference, Exception>> Function({
    required String tripId,
    required String? startDate,
    required String? endDate,
  })?
  savePersonalItinerary,
  Future<Result<StopAttendance, Exception>> Function({
    required String stopId,
    required String status,
    required String? joinLocalDate,
    required String? joinLocalTime,
    required String? leaveLocalDate,
    required String? leaveLocalTime,
    required String? timezone,
  })?
  setStopAttendance,
  Future<Result<ScheduleAttendance, Exception>> Function({
    required String scheduleId,
    required String status,
  })?
  setScheduleAttendance,
  void Function(double latitude, double longitude, String? destinationId)?
  onPlaceCreate,
}) => GlobalItineraryGateway(
  listStops: (_) async => Result.success(stops),
  listSchedules: (_) async => Result.success(schedules),
  createSchedule: writer?.createSchedule ??
      ({
        required scheduleId,
        required tripId,
        required title,
        required description,
        required sortOrder,
        required status,
        required placeId,
        stopId,
        departureStopId,
        arrivalStopId,
        required localStartDate,
        required localStartTime,
        required timezone,
        required localEndDate,
        required localEndTime,
        required endTimezone,
      }) async {
        onCreate?.call(placeId, stopId, status);
        if (acceptWrite != null && !await acceptWrite()) {
          return Result.failure(Exception('offline'));
        }
        return Result.success(_schedule(
          id: scheduleId,
          title: title,
          status: status,
          date: localStartDate,
          time: localStartTime,
          stopId: stopId,
          departure: departureStopId,
          arrival: arrivalStopId,
        ));
      },
  createPlace: writer?.createPlace ?? ({
    required placeId,
    required tripId,
    required name,
    required address,
    required latitude,
    required longitude,
    required category,
    required memo,
    required destinationId,
    required provider,
    required providerPlaceId,
  }) async {
    onPlaceCreate?.call(latitude, longitude, destinationId);
    return Result.success(
      GlobalPlace(
        id: 'place',
        tripId: tripId,
        name: name,
        address: address,
        latitude: latitude,
        longitude: longitude,
        category: category,
        memo: memo,
        review: null,
        createdBy: 'self',
        createdAt: 'now',
        updatedAt: 'now',
        destinationId: destinationId,
        provider: provider,
        providerPlaceId: providerPlaceId,
      ),
    );
  },
  saveScheduleContext:
      ({
        required scheduleId,
        required tripId,
        stopId,
        departureStopId,
        arrivalStopId,
        required localStartDate,
        required localStartTime,
        required timezone,
        required localEndDate,
        required localEndTime,
        required endTimezone,
        required status,
      }) async {
        onSave?.call(scheduleId, status);
        final item = schedules.firstWhere((item) => item.id == scheduleId);
        return Result.success(_schedule(
          id: item.id, title: item.title, status: status,
          date: localStartDate, time: localStartTime, stopId: stopId,
          departure: departureStopId, arrival: arrivalStopId,
        ));
      },
  searchGooglePlaces:
      ({
        required query,
        maxResultCount = 5,
        searchKind = 'place',
        required context,
      }) async => await onSearch?.call(context) ?? const Result.success([]),
  getMyPersonalItinerary: getPersonalItinerary,
  setMyPersonalItinerary: savePersonalItinerary,
  listStopAttendance: (_) async => const Result.success([]),
  setMyStopAttendance:
      setStopAttendance ??
      ({
        required stopId,
        required status,
        required joinLocalDate,
        required joinLocalTime,
        required leaveLocalDate,
        required leaveLocalTime,
        required timezone,
      }) async => Result.success(
        StopAttendance(
          stopId: stopId,
          userId: 'self',
          status: status,
          joinLocalDate: joinLocalDate,
          joinLocalTime: joinLocalTime,
          leaveLocalDate: leaveLocalDate,
          leaveLocalTime: leaveLocalTime,
          timezone: timezone,
          updatedAt: 'now',
        ),
      ),
  listScheduleAttendance: (_) async => const Result.success([]),
  setMyScheduleAttendance:
      setScheduleAttendance ??
      ({required scheduleId, required status}) async => Result.success(
        ScheduleAttendance(
          scheduleId: scheduleId,
          userId: 'self',
          status: status,
          updatedAt: 'now',
        ),
      ),
);

TripStop _stop(String id, int position, String city) =>
    _stopWithDates(id, position, city, '2026-06-04', '2026-06-07');

TripStop _stopWithDates(
  String id,
  int position,
  String city,
  String? startDate,
  String? endDate,
) => TripStop(
  id: id,
  tripId: 'trip',
  destinationId: 'destination-$id',
  position: position,
  localStartDate: startDate,
  localEndDate: endDate,
  timezone: id == 'milan' ? 'Europe/Rome' : 'Europe/Zurich',
  visitKind: 'planned',
  createdBy: 'self',
  createdAt: 'now',
  updatedAt: 'now',
  destination: DestinationIdentity(
    id: 'destination-$id',
    scope: 'city',
    cityId: 'city-$id',
    countryIso2: id == 'milan' ? 'IT' : 'CH',
    admin1Code: null,
    admin1Name: null,
    cityName: city,
    latitude: null,
    longitude: null,
    timezone: id == 'milan' ? 'Europe/Rome' : 'Europe/Zurich',
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'self',
    confirmedAt: 'now',
  ),
);

GooglePlaceSearchResult _placeResult(String name, {String? cityId}) =>
    GooglePlaceSearchResult(
      name: name,
      address: 'address',
      latitude: 1,
      longitude: 2,
      category: 'landmark',
      coverImage: '',
      photoName: null,
      photoUrl: null,
      provider: 'google',
      providerPlaceId: 'provider-$name',
      countryIso2: null,
      admin1Name: null,
      cityName: null,
      searchContext: GoogleSearchContext(
        tripId: 'trip',
        stopId: null,
        cityId: cityId,
      ),
    );

GlobalSchedule _schedule({
  required String id,
  required String title,
  String category = '관광',
  String status = 'confirmed',
  String? date,
  String? time,
  String? stopId,
  String? departure,
  String? arrival,
}) => GlobalSchedule(
  id: id,
  tripId: 'trip',
  placeId: null,
  title: title,
  description: '{"memo":"kept","category":"$category"}',
  startAt: null,
  endAt: null,
  sortOrder: 1,
  createdBy: 'self',
  createdAt: 'now',
  updatedAt: 'now',
  status: status,
  stopId: stopId,
  departureStopId: departure,
  arrivalStopId: arrival,
  localStartDate: date,
  localStartTime: time,
  timezone: date == null ? null : 'Europe/Rome',
  localEndDate: null,
  localEndTime: null,
  endTimezone: null,
  votes: const [],
);
