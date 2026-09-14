import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  testWidgets('explicit back and Done return to the pushed route', (
    tester,
  ) async {
    final router = _router(initialLocation: '/source');
    addTearDown(router.dispose);
    await _pumpEditorApp(tester, router: router);

    await tester.tap(find.text('여행 수정 열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('route-editor-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('source-route')), findsOneWidget);

    await tester.tap(find.text('여행 수정 열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('route-editor-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('source-route')), findsOneWidget);
  });

  testWidgets('standalone back and Done fall back to their trip', (
    tester,
  ) async {
    final router = _router(initialLocation: '/trips/trip-1/route');
    addTearDown(router.dispose);
    await _pumpEditorApp(tester, router: router);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('route-editor-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trip-route')), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/trips/trip-1');

    router.go('/trips/trip-1/route');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('route-editor-done')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('trip-route')), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/trips/trip-1');
  });

  testWidgets(
    'an in-flight autosave blocks every exit without duplicating it',
    (tester) async {
      final gateway = _PendingSaveGateway()..stops.add(_stop());
      final router = _router(initialLocation: '/source');
      addTearDown(router.dispose);
      await _pumpEditorApp(tester, router: router, gateway: gateway);
      await tester.tap(find.text('여행 수정 열기'));
      await tester.pumpAndSettle();

      final element = tester.element(find.byType(TripRouteEditorScreen));
      final container = ProviderScope.containerOf(element);
      final save = container
          .read(tripRouteEditorControllerProvider('trip-1').notifier)
          .edit(
            stop: gateway.stops.single,
            startDate: null,
            endDate: null,
            timezone: 'Europe/Zurich',
          );
      await gateway.saveStarted.future.timeout(const Duration(seconds: 2));
      await tester.pump();

      expect(
        tester
            .widget<BackButton>(find.byKey(const Key('route-editor-back')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('route-editor-done')))
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(TripRouteEditorScreen), findsOneWidget);
      expect(gateway.upsertCalls, 1);

      gateway.saveResult.complete(Result.success(gateway.stops.single));
      await save.timeout(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('route-editor-done')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('source-route')), findsOneWidget);
      expect(gateway.upsertCalls, 1);
    },
  );

  testWidgets('header actions fit phone and tablet widths', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(768, 1024),
    ]) {
      tester.view.physicalSize = size;
      final router = _router(initialLocation: '/trips/trip-1/route');
      await _pumpEditorApp(tester, router: router);
      await tester.pumpAndSettle();

      expect(
        find.text(size.width < 360 ? '여행 관리' : '여행 관리: 방문 도시와 날짜'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('route-editor-back')), findsOneWidget);
      expect(find.byKey(const Key('route-editor-done')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');
      router.dispose();
    }
  });
}

GoRouter _router({required String initialLocation}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    GoRoute(
      path: '/source',
      builder:
          (context, _) => Scaffold(
            key: const Key('source-route'),
            body: TextButton(
              onPressed: () => context.push('/trips/trip-1/route'),
              child: const Text('여행 수정 열기'),
            ),
          ),
    ),
    GoRoute(
      path: '/trips/:tripId',
      builder:
          (_, state) => Scaffold(
            key: const Key('trip-route'),
            body: Text('여행 ${state.pathParameters['tripId']}'),
          ),
    ),
    GoRoute(
      path: '/trips/:tripId/route',
      builder:
          (_, state) =>
              TripRouteEditorScreen(tripId: state.pathParameters['tripId']!),
    ),
  ],
);

Future<void> _pumpEditorApp(
  WidgetTester tester, {
  required GoRouter router,
  FakeGlobalTripGateway? gateway,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      globalTripGatewayProvider.overrideWithValue(
        gateway ?? FakeGlobalTripGateway(),
      ),
      currentWorkspaceViewerProvider.overrideWithValue(
        const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
      ),
    ],
    child: MaterialApp.router(theme: lightTheme, routerConfig: router),
  ),
);

class _PendingSaveGateway extends FakeGlobalTripGateway {
  final saveStarted = Completer<void>();
  final saveResult = Completer<Result<TripStop, Exception>>();

  @override
  Future<Result<TripStop, Exception>> upsertStop({
    required String? stopId,
    required String tripId,
    required String destinationId,
    required int position,
    required String? localStartDate,
    required String? localEndDate,
    required String? timezone,
  }) {
    upsertCalls++;
    saveStarted.complete();
    return saveResult.future;
  }
}

TripStop _stop() => const TripStop(
  id: 'stop-1',
  tripId: 'trip-1',
  destinationId: 'zurich',
  position: 0,
  localStartDate: null,
  localEndDate: null,
  timezone: 'Europe/Zurich',
  visitKind: 'visit',
  createdBy: 'user-1',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  destination: DestinationIdentity(
    id: 'zurich',
    scope: 'city',
    cityId: 'zurich',
    countryIso2: 'CH',
    admin1Code: null,
    admin1Name: null,
    cityName: 'Zurich',
    latitude: null,
    longitude: null,
    timezone: 'Europe/Zurich',
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: null,
    confirmedAt: '2026-01-01T00:00:00Z',
  ),
);
