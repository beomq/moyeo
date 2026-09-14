import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  test(
    'deleting the middle stop publishes two stops and refreshes workspace',
    () async {
      final gateway =
          FakeGlobalTripGateway()
            ..stops.addAll([
              _stop('stop-1', 0),
              _stop('stop-2', 1),
              _stop('stop-3', 2),
            ]);
      final workspace = _TrackingWorkspace();
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
          currentUserTripWorkspaceProvider.overrideWith(() => workspace),
        ],
      );
      addTearDown(container.dispose);
      final workspaceSubscription = container.listen(
        currentUserTripWorkspaceProvider('trip-1'),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(workspaceSubscription.close);
      expect(workspace.buildCalls, 1);
      final loaded = Completer<void>();
      final subscription = container.listen(
        tripRouteEditorControllerProvider('trip-1'),
        (_, next) {
          if (!next.loading && next.stops.length == 3 && !loaded.isCompleted) {
            loaded.complete();
          }
        },
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await loaded.future.timeout(const Duration(seconds: 2));

      await container
          .read(tripRouteEditorControllerProvider('trip-1').notifier)
          .remove(gateway.stops[1]);

      final state = container.read(tripRouteEditorControllerProvider('trip-1'));
      expect(state.stops.map((stop) => stop.id), ['stop-1', 'stop-3']);
      expect(state.error, isNull);
      expect(state.mutating, isFalse);
      container.read(currentUserTripWorkspaceProvider('trip-1'));
      expect(workspace.buildCalls, 2);
    },
  );

  test(
    'failed delete preserves all visible stops and publishes the error',
    () async {
      final gateway =
          _FailingDeleteGateway()
            ..stops.addAll([
              _stop('stop-1', 0),
              _stop('stop-2', 1),
              _stop('stop-3', 2),
            ]);
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
        ],
      );
      addTearDown(container.dispose);
      final loaded = Completer<void>();
      final subscription = container.listen(
        tripRouteEditorControllerProvider('trip-1'),
        (_, next) {
          if (!next.loading && next.stops.length == 3 && !loaded.isCompleted) {
            loaded.complete();
          }
        },
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      await loaded.future.timeout(const Duration(seconds: 2));
      final before = List<TripStop>.of(
        container.read(tripRouteEditorControllerProvider('trip-1')).stops,
      );

      await container
          .read(tripRouteEditorControllerProvider('trip-1').notifier)
          .remove(before[1]);

      final state = container.read(tripRouteEditorControllerProvider('trip-1'));
      expect(state.stops, hasLength(3));
      for (var index = 0; index < before.length; index++) {
        expect(state.stops[index], same(before[index]));
      }
      expect(state.error, '구간 삭제 실패');
      expect(state.mutating, isFalse);
    },
  );
}

class _FailingDeleteGateway extends FakeGlobalTripGateway {
  @override
  Future<Result<void, Exception>> deleteStop(String stopId) async {
    deleteCalls++;
    return Result.failure(Exception('구간 삭제 실패'));
  }
}

class _TrackingWorkspace extends CurrentUserTripWorkspaceViewModel {
  int buildCalls = 0;

  @override
  TripWorkspaceState build(String tripId) {
    buildCalls++;
    return const TripWorkspaceState.success(_workspace);
  }
}

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-1',
    title: 'delete fixture',
    startDate: '2026-09-01',
    endDate: '2026-09-03',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

TripStop _stop(String id, int position) => TripStop(
  id: id,
  tripId: 'trip-1',
  destinationId: 'destination-$position',
  position: position,
  localStartDate: null,
  localEndDate: null,
  timezone: null,
  visitKind: 'visit',
  createdBy: 'user-1',
  createdAt: '2026-09-12T00:00:00Z',
  updatedAt: '2026-09-12T00:00:00Z',
  destination: null,
);
