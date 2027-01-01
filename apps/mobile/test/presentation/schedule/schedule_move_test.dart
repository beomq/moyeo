import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/itinerary_provider.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/schedule/screens/schedule_reorder_screen.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'schedule_move_fixture.dart';

void main() {
  final provider = tripScheduleViewModelProvider('trip');
  late ProviderContainer container;
  late TripScheduleViewModel vm;
  late Completer<http.Response> reply;
  late List<http.Request> requests;

  setUp(() {
    requests = [];
    reply = Completer();
    final client = SupabaseClient(
      'http://test.invalid',
      'fixture',
      accessToken: () async => 'fixture',
      httpClient: MockClient((request) async {
        requests.add(request);
        final response = await reply.future;
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    );
    sl.registerSingleton<TripRepository>(TripRepository(client: client));
    container = ProviderContainer(
      overrides: [
        itineraryProvider.overrideWithValue(
          ItineraryRepository(client: client),
        ),
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'owner', generation: 1),
        ),
        currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
        globalItineraryControllerProvider.overrideWith(_City.new),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await sl.reset();
      await client.dispose();
    });
    vm = container.read(provider.notifier)..initialize([_event]);
  });

  Future<void> move() async {
    await vm.reorderToDay(
      scheduleId: 'visit',
      targetDayKey: _next,
      targetPosition: 0,
      tripStartDate: _day,
    );
  }

  test(
    'shift-both: empty day across DST updates both clocks and cache',
    () async {
      final city = globalItineraryControllerProvider('trip');
      expect(container.read(city).schedules.single.localEndDate, _day);
      expect(
        container.read(daySchedulesProvider((tripId: 'trip', dayKey: _day))),
        [_event],
      );
      final pending = move();
      final preview = container.read(provider).single;
      reply.complete(
        http.Response(
          jsonEncode([
            {
              'id': 'visit',
              'trip_id': 'trip',
              'sort_order': 1,
              'local_start_date': _next,
              'local_end_date': _next,
              'start_at': '${_next}T13:00:00+00:00',
              'end_at': '${_next}T14:00:00+00:00',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await pending;
      expect(preview.localEndDate, _next);
      expect(preview.startAt, '${_next}T13:00:00.000Z');
      expect(preview.endAt, '${_next}T14:00:00.000Z');
      expect(requests.single.url.path, '/rest/v1/rpc/move_trip_schedule');
      expect(jsonDecode(requests.single.body)['p_expected_days'], {
        _day: {'visit': 8},
        _next: {},
      });
      expect(jsonDecode(requests.single.body)['p_context'], {
        'start_at': _event.startAt,
        'end_at': _event.endAt,
        'local_end_date': _day,
        'new_start_at': '${_next}T13:00:00.000Z',
        'new_end_at': '${_next}T14:00:00.000Z',
        'legacy_timezone': 'Asia/Seoul',
      });
      final saved = container.read(
        daySchedulesProvider((tripId: 'trip', dayKey: _next)),
      );
      expect(saved.single.endAt, '${_next}T14:00:00+00:00');
      expect(saved.single.sortOrder, 1);
      expect(saved.single.description, 'memo');
      expect(container.read(city).schedules.single.localEndDate, _next);
      expect(container.read(city).scope, 'city');
    },
  );

  test('a legacy visit before 09:00 is dragged by its Korean day', () async {
    // 07:00 in Korea on _day, which is still the day before in UTC.
    const answered = '2026-03-06T22:00:00+00:00';
    vm.initialize(const [
      ScheduleItem(
        id: 'visit',
        tripId: 'trip',
        title: '박물관',
        description: 'memo',
        startAt: answered,
        endAt: answered,
        sortOrder: 8,
        createdBy: 'owner',
        status: 'confirmed',
      ),
    ]);
    reply.complete(
      http.Response(
        jsonEncode([
          {
            'id': 'visit',
            'trip_id': 'trip',
            'sort_order': 1,
            'local_start_date': null,
            'local_end_date': null,
            'start_at': '${_day}T22:00:00+00:00',
            'end_at': '${_day}T22:00:00+00:00',
          },
        ]),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    await move();
    final sent = jsonDecode(requests.single.body);
    expect(sent['p_expected_days'], {
      _day: {'visit': 8},
      _next: {},
    });
    expect(sent['p_context']['start_at'], answered);
    expect(sent['p_context']['legacy_timezone'], 'Asia/Seoul');
    final saved = container.read(provider).single;
    expect(scheduleDateKey(saved), _next);
    expect(scheduleTimeLabel(saved), '07:00');
  });

  for (final flat in [true, false]) {
    test(
      'no-half-order: same day via flat=$flat rolls back both positions',
      () async {
        final other = _event.copyWith(id: 'second', sortOrder: 9);
        final wish = _event.copyWith(id: 'wish', status: 'wishlist');
        vm.initialize([other, _event, wish]);
        final before = container.read(provider);
        final pending =
            flat
                ? vm.reorderFlat(0, 2, _day)
                : vm.reorderSchedulesInDay(_day, 0, 2, _day);
        expect(
          {for (final s in container.read(provider)) s.id: s.sortOrder},
          {'visit': 2, 'second': 1, 'wish': 8},
        );
        reply.complete(http.Response('{}', 409));
        await pending;
        expect(jsonDecode(requests.single.body)['p_ordered_days'], {
          _day: ['second', 'visit'],
        });
        expect(container.read(provider), same(before));
      },
    );
  }

  test('이동 중 받은 최신 순서로 충돌 후 다시 시도한다', () async {
    final pending = move();
    await move();
    vm.initialize([_event.copyWith(sortOrder: 4)]);
    final latest = _event.copyWith(title: '새 박물관', sortOrder: 2);
    vm.initialize([latest]);
    expect(container.read(provider).single.localStartDate, _next);
    reply.complete(http.Response('{}', 409));
    await pending;
    expect(requests, hasLength(1));
    final displayed = container.read(provider);

    reply = Completer();
    reply.complete(http.Response('{}', 409));
    await move();
    expect(requests, hasLength(2));
    expect(jsonDecode(requests.last.body)['p_expected_days'], {
      _day: {'visit': 2},
      _next: {},
    });
    expect(displayed, [latest]);
  });

  test('no-half-order: disposed controller ignores a late response', () async {
    final pending = move();
    container.invalidate(provider);
    reply.complete(http.Response('{}', 409));
    await expectLater(pending, completes);
    expect(container.read(provider), isEmpty);
  });

  test(
    'no-half-order: incomplete success restores snapshot and permits retry',
    () async {
      reply.complete(http.Response('[]', 200));
      await move();
      expect(container.read(provider), [_event]);
      reply = Completer();
      reply.complete(http.Response('{}', 403));
      await move();
      expect(requests, hasLength(2));
      expect(container.read(provider), [_event]);
    },
  );

  test('no-half-order: undated transition stays in explicit editing', () async {
    final message = await vm.reorderToDay(
      scheduleId: 'visit',
      targetDayKey: 'undated',
      targetPosition: 0,
      tripStartDate: _day,
    );
    expect(message, isNotNull);
    expect(container.read(provider), [_event]);
    expect(requests, isEmpty);
  });

  test(
    'no-half-order: DST gap leaves the list unchanged without a write',
    () async {
      final gap = _event.copyWith(
        localStartTime: '02:30:00',
        startAt: '${_day}T07:30:00Z',
      );
      vm.initialize([gap]);
      reply.complete(http.Response('{}', 409));
      await move();
      expect(container.read(provider), [gap]);
      expect(requests, isEmpty);
    },
  );

  testWidgets(
    'no-half-order: pending drag blocks close and failure restores list',
    (tester) async {
      reply = Completer();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: lightTheme,
            home: const ScheduleReorderScreen(
              tripId: 'trip',
              tripStartDate: _day,
              tripEndDate: _next,
            ),
          ),
        ),
      );
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.onReorder(1, 3);
      list.onReorder(1, 3);
      await tester.pump();
      expect(container.read(provider).single.localStartDate, _next);
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNull,
      );
      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed,
        isNull,
      );
      expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);
      reply.complete(http.Response('{"message":"schedule_move_stale"}', 409));
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
      expect(container.read(provider), [_event]);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNotNull,
      );
    },
  );
}
