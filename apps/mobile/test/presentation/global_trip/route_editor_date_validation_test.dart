import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  group('route editor stop dates', () {
    testWidgets('uses a trip-bounded calendar and persists its selection', (
      tester,
    ) async {
      final gateway = FakeGlobalTripGateway();
      await gateway.upsertStop(
        stopId: null,
        tripId: 'trip-1',
        destinationId: 'zurich',
        position: 0,
        localStartDate: null,
        localEndDate: null,
        timezone: 'Europe/Zurich',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(
              _BoundedWorkspace.new,
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const TripRouteEditorScreen(tripId: 'trip-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('구간 수정'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stop-start-date')), findsNothing);
      expect(find.byKey(const Key('stop-end-date')), findsNothing);
      await tester.tap(find.byKey(const Key('stop-date-range')));
      await tester.pumpAndSettle();

      final dialog = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(dialog.firstDate, DateTime(2026, 6, 3));
      expect(dialog.lastDate, DateTime(2026, 6, 9));
      expect(dialog.initialEntryMode, DatePickerEntryMode.calendarOnly);

      await tester.tap(find.text('4'));
      await tester.pump();
      await tester.tap(find.text('7'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('2026-06-04 - 2026-06-07'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('stop-timezone')),
        'Europe/Zurich',
      );
      await tester.tap(find.byKey(const Key('save-stop-edit')));
      await tester.pumpAndSettle();

      expect(find.text('구간 수정'), findsNothing);
      expect(find.text('2026-06-04 - 2026-06-07'), findsOneWidget);
      expect(gateway.upsertCalls, 2);
      expect(gateway.stops.single.id, 'stop-1');
      expect(gateway.stops.single.localStartDate, '2026-06-04');
      expect(gateway.stops.single.localEndDate, '2026-06-07');
      expect(gateway.stops.single.timezone, 'Europe/Zurich');
    });

    testWidgets(
      'blocks stale saved dates without silently clipping persistence',
      (tester) async {
        final gateway = FakeGlobalTripGateway();
        await gateway.upsertStop(
          stopId: 'existing-stop',
          tripId: 'trip-1',
          destinationId: 'zurich',
          position: 0,
          localStartDate: '2026-06-01',
          localEndDate: '2026-06-12',
          timezone: 'Europe/Zurich',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              globalTripGatewayProvider.overrideWithValue(gateway),
              currentWorkspaceViewerProvider.overrideWithValue(
                const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
              ),
              currentUserTripWorkspaceProvider.overrideWith(
                _BoundedWorkspace.new,
              ),
            ],
            child: MaterialApp(
              theme: lightTheme,
              home: const TripRouteEditorScreen(tripId: 'trip-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('구간 수정'));
        await tester.pumpAndSettle();

        expect(find.textContaining('여행 기간 밖'), findsOneWidget);
        await tester.tap(find.byKey(const Key('save-stop-edit')));
        await tester.pump();
        expect(find.text('구간 수정'), findsOneWidget);
        expect(gateway.upsertCalls, 1);

        await tester.tap(find.byKey(const Key('stop-date-range')));
        await tester.pumpAndSettle();
        final dialog = tester.widget<DateRangePickerDialog>(
          find.byType(DateRangePickerDialog),
        );
        expect(dialog.initialDateRange?.start, DateTime(2026, 6, 3));
        expect(dialog.initialDateRange?.end, DateTime(2026, 6, 9));
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(find.text('2026-06-03 - 2026-06-09'), findsOneWidget);
        expect(gateway.stops.single.id, 'existing-stop');
        expect(gateway.stops.single.localStartDate, '2026-06-01');
        expect(gateway.stops.single.localEndDate, '2026-06-12');
        expect(gateway.upsertCalls, 1);
      },
    );

    testWidgets('shows an explicit error when trip bounds are invalid', (
      tester,
    ) async {
      final gateway = FakeGlobalTripGateway();
      await gateway.upsertStop(
        stopId: 'stop-1',
        tripId: 'trip-1',
        destinationId: 'zurich',
        position: 0,
        localStartDate: null,
        localEndDate: null,
        timezone: 'Europe/Zurich',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(
              _InvalidBoundsWorkspace.new,
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const TripRouteEditorScreen(tripId: 'trip-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('구간 수정'));
      await tester.pump();

      expect(find.textContaining('시작일과 종료일이 올바르지 않아'), findsOneWidget);
      expect(find.text('구간 수정'), findsNothing);
      expect(gateway.upsertCalls, 1);
    });

    testWidgets('keeps an explicit unknown period without changing timezone', (
      tester,
    ) async {
      final gateway = FakeGlobalTripGateway();
      await gateway.upsertStop(
        stopId: 'known-stop',
        tripId: 'trip-1',
        destinationId: 'zurich',
        position: 0,
        localStartDate: '2026-06-04',
        localEndDate: '2026-06-07',
        timezone: 'Europe/Zurich',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(
              _BoundedWorkspace.new,
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const TripRouteEditorScreen(tripId: 'trip-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('구간 수정'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, '날짜 미정'));
      await tester.tap(find.byKey(const Key('save-stop-edit')));
      await tester.pumpAndSettle();

      expect(gateway.stops.single.id, 'known-stop');
      expect(gateway.stops.single.localStartDate, isNull);
      expect(gateway.stops.single.localEndDate, isNull);
      expect(gateway.stops.single.timezone, 'Europe/Zurich');
    });

    test('rejects an out-of-trip range before calling the gateway', () async {
      final gateway = FakeGlobalTripGateway();
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        tripRouteEditorControllerProvider('trip-1'),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final controller = container.read(
        tripRouteEditorControllerProvider('trip-1').notifier,
      );
      await controller.load();

      expect(
        await controller.edit(
          stop: _stop(),
          startDate: '2026-06-02',
          endDate: '2026-06-07',
          timezone: 'Europe/Zurich',
          tripBounds: TripDateBounds.parse('2026-06-03', '2026-06-09'),
        ),
        isFalse,
      );
      expect(gateway.upsertCalls, 0);
      expect(
        container.read(tripRouteEditorControllerProvider('trip-1')).error,
        contains('여행 기간 밖'),
      );
    });

    test('rejects invalid dates before calling the gateway', () async {
      final gateway = FakeGlobalTripGateway();
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        tripRouteEditorControllerProvider('trip-1'),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final controller = container.read(
        tripRouteEditorControllerProvider('trip-1').notifier,
      );
      await controller.load();
      final stop = _stop();

      for (final dates in <(String?, String?)>[
        ('2026-09-10', null),
        (null, '2026-09-12'),
        ('2026/09/10', '2026-09-12'),
        ('2026-02-30', '2026-03-02'),
      ]) {
        expect(
          await controller.edit(
            stop: stop,
            startDate: dates.$1,
            endDate: dates.$2,
            timezone: null,
          ),
          isFalse,
        );
      }

      expect(gateway.upsertCalls, 0);
      expect(
        container.read(tripRouteEditorControllerProvider('trip-1')).error,
        isNotNull,
      );
    });

    test(
      'accepts both valid dates or neither and retains overlap behavior',
      () {
        expect(validateStopDates(null, null).isValid, isTrue);
        expect(validateStopDates('2026-09-10', '2026-09-12').isValid, isTrue);
        expect(
          TripRouteEditorState(
            loading: false,
            stops: [
              _stop(id: 'one', startDate: '2026-09-10', endDate: '2026-09-12'),
              _stop(id: 'two', startDate: '2026-09-12', endDate: '2026-09-14'),
            ],
          ).hasOverlap,
          isTrue,
        );
      },
    );
  });
}

abstract class _StaticWorkspace extends CurrentUserTripWorkspaceViewModel {
  @override
  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) async => const Result.success(_workspace);
}

class _InvalidBoundsWorkspace extends _StaticWorkspace {
  @override
  TripWorkspaceState build(String tripId) => TripWorkspaceState.success(
    _workspace.copyWith(trip: _workspace.trip.copyWith(startDate: '')),
  );
}

class _BoundedWorkspace extends _StaticWorkspace {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);
}

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-1',
    title: 'Alps',
    startDate: '2026-06-03',
    endDate: '2026-06-09',
    description: '',
    baseCurrency: 'CHF',
  ),
  members: [],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

TripStop _stop({String id = 'stop-1', String? startDate, String? endDate}) =>
    TripStop(
      id: id,
      tripId: 'trip-1',
      destinationId: 'zurich',
      position: 0,
      localStartDate: startDate,
      localEndDate: endDate,
      timezone: 'Europe/Zurich',
      visitKind: 'visit',
      createdBy: 'user-1',
      createdAt: '2026-01-01T00:00:00Z',
      updatedAt: '2026-01-01T00:00:00Z',
      destination: null,
    );
