import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_controller.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_controller.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  test(
    'city selections persist across country and search changes in order',
    () async {
      final gateway = FakeGlobalTripGateway();
      gateway.citiesByCountry['CH'] = [
        city(id: 'zurich', country: 'CH', name: 'Zurich', visits: 2),
        for (var index = 1; index < 30; index++)
          city(id: 'ch-$index', country: 'CH', name: 'Swiss city $index'),
      ];
      gateway.pageTwoByCountry['CH'] = [
        city(id: 'geneva', country: 'CH', name: 'Geneva'),
      ];
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        globalCityPickerControllerProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final controller = container.read(
        globalCityPickerControllerProvider.notifier,
      );

      await controller.initialize(const []);
      await controller.loadCities();
      controller.toggleCity(
        gateway.citiesByCountry['CH']!.first,
        allowMultiple: true,
      );
      await controller.loadMore();
      expect(
        container.read(globalCityPickerControllerProvider).cities.last.name,
        'Geneva',
      );
      await controller.selectCountry('IT');
      controller.toggleCity(
        gateway.citiesByCountry['IT']!.single,
        allowMultiple: true,
      );
      controller.setQuery('Mil');
      await controller.search();

      final state = container.read(globalCityPickerControllerProvider);
      expect(state.selections.map((item) => item.key), ['zurich', 'milan']);
      expect(state.cities.single.name, 'Milan');
    },
  );

  test('partial stop failure retries without creating another trip', () async {
    final gateway = FakeGlobalTripGateway()..failUpsertCallOnce = 2;
    final container = ProviderContainer(
      overrides: [
        globalTripGatewayProvider.overrideWithValue(gateway),
        currentWorkspaceViewerProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(
      globalTripCreateControllerProvider,
      (_, __) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final controller = container.read(
      globalTripCreateControllerProvider.notifier,
    );
    controller.setTitle('Europe');
    controller.setDates(
      DateTimeRangeValue(DateTime(2026, 6, 1), DateTime(2026, 6, 9)),
    );
    controller.setDestinations([
      GlobalDestinationSelection.catalog(gateway.citiesByCountry['CH']!.single),
      GlobalDestinationSelection.catalog(gateway.citiesByCountry['IT']!.single),
    ]);

    final first = await controller.submit();
    expect(first.when(success: (_) => false, failure: (_) => true), isTrue);
    var state = container.read(globalTripCreateControllerProvider);
    expect(state.createdTripId, 'trip-1');
    expect(state.completedStopCount, 1);
    expect(state.pendingDestinationId, 'milan');

    final second = await controller.submit();
    expect(second.when(success: (_) => true, failure: (_) => false), isTrue);
    state = container.read(globalTripCreateControllerProvider);
    expect(gateway.createCalls, 1);
    expect(state.completedStopCount, 2);
    expect(state.error, isNull);
  });

  test('disposed picker invalidates its pending country request', () async {
    final gateway = _DeferredCountriesGateway();
    final container = ProviderContainer(
      overrides: [
        globalTripGatewayProvider.overrideWithValue(gateway),
        currentWorkspaceViewerProvider.overrideWithValue(null),
      ],
    );
    final subscription = container.listen(
      globalCityPickerControllerProvider,
      (_, __) {},
      fireImmediately: true,
    );
    final pending = container
        .read(globalCityPickerControllerProvider.notifier)
        .initialize(const []);
    await gateway.started.future;

    subscription.close();
    container.dispose();
    gateway.response.complete(Result.success(gateway.countries));

    await pending;
  });

  test(
    'viewer and missing accepted roles reject route mutation handlers',
    () async {
      for (final role in <String?>['viewer', null]) {
        final gateway = FakeGlobalTripGateway()..acceptedRole = role;
        final container = ProviderContainer(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
          ],
        );
        final subscription = container.listen(
          tripRouteEditorControllerProvider('trip-1'),
          (_, __) {},
          fireImmediately: true,
        );
        final controller = container.read(
          tripRouteEditorControllerProvider('trip-1').notifier,
        );
        await controller.load();

        final selection = GlobalDestinationSelection.catalog(
          gateway.citiesByCountry['CH']!.single,
        );
        final stop = _stop('existing-stop');
        gateway.stops.add(stop);
        await controller.add(selection);
        await controller.edit(
          stop: stop,
          startDate: null,
          endDate: null,
          timezone: null,
        );
        await controller.remove(stop);
        await controller.reorder(0, 0);

        final state = container.read(
          tripRouteEditorControllerProvider('trip-1'),
        );
        expect(state.canMutate, isFalse);
        expect(state.error, '여행 구간을 변경할 권한이 없습니다.');
        expect(gateway.upsertCalls, 0);
        expect(gateway.deleteCalls, 0);
        expect(gateway.reorderCalls, 0);
        expect(gateway.stops, [stop]);
        subscription.close();
        container.dispose();
      }
    },
  );

  test(
    'account generation change prevents an older route response from publishing',
    () async {
      final gateway = _DeferredStopsGateway();
      final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
        (ref) => const WorkspaceViewerIdentity(userId: 'user-a', generation: 1),
      );
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(viewerProvider),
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

      await gateway.firstStarted.future;
      container.read(viewerProvider.notifier).state =
          const WorkspaceViewerIdentity(userId: 'user-b', generation: 2);
      await gateway.secondStarted.future;
      gateway.second.complete(Result.success([_stop('new-user-stop')]));
      await gateway.secondPublished.future;
      gateway.first.complete(Result.success([_stop('old-user-stop')]));
      await gateway.firstReturned.future;

      expect(
        container
            .read(tripRouteEditorControllerProvider('trip-1'))
            .stops
            .single
            .id,
        'new-user-stop',
      );
    },
  );

  testWidgets(
    'picker renders country rail, visit badge, and removable count CTA',
    (tester) async {
      final gateway = FakeGlobalTripGateway();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const GlobalCityPickerScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Switzerland'), findsOneWidget);
      expect(find.text('Zurich'), findsOneWidget);
      expect(find.text('다녀옴 2회'), findsOneWidget);
      await tester.tap(find.text('Zurich'));
      await tester.pump();
      expect(find.text('선택한 도시 1곳 추가'), findsOneWidget);
      expect(find.textContaining('Zurich · CH ×'), findsOneWidget);
    },
  );

  testWidgets(
    'route editor performs real nullable-date and timezone form save',
    (tester) async {
      final gateway = FakeGlobalTripGateway();
      final selection = GlobalDestinationSelection.catalog(
        gateway.citiesByCountry['CH']!.single,
      );
      final destination = identity(selection);
      await gateway.upsertStop(
        stopId: null,
        tripId: 'trip-1',
        destinationId: destination.id,
        position: 0,
        localStartDate: null,
        localEndDate: null,
        timezone: destination.timezone,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const TripRouteEditorScreen(tripId: 'trip-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('날짜 미정'), findsOneWidget);

      await tester.tap(find.byTooltip('구간 수정'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('stop-start-date')),
        '2026-06-04',
      );
      await tester.enterText(
        find.byKey(const Key('stop-end-date')),
        '2026-06-07',
      );
      await tester.enterText(
        find.byKey(const Key('stop-timezone')),
        'Europe/Zurich',
      );
      await tester.tap(find.byKey(const Key('save-stop-edit')));
      await tester.pumpAndSettle();

      expect(find.text('2026-06-04 - 2026-06-07'), findsOneWidget);
      expect(gateway.stops.single.timezone, 'Europe/Zurich');
    },
  );

  testWidgets('viewer route controls are visibly disabled', (tester) async {
    final gateway = FakeGlobalTripGateway()..acceptedRole = 'viewer';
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
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const TripRouteEditorScreen(tripId: 'trip-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<AppIconButton>(
            find.byWidgetPredicate(
              (widget) => widget is AppIconButton && widget.tooltip == '구간 수정',
            ),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<AppIconButton>(
            find.byWidgetPredicate(
              (widget) => widget is AppIconButton && widget.tooltip == '구간 삭제',
            ),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<CustomButton>(find.byKey(const Key('add-trip-stop')))
          .enabled,
      isFalse,
    );
  });
}

class _DeferredCountriesGateway extends FakeGlobalTripGateway {
  final started = Completer<void>();
  final response = Completer<Result<List<CountryOption>, Exception>>();

  @override
  Future<Result<List<CountryOption>, Exception>> listCountries() {
    started.complete();
    return response.future;
  }
}

class _DeferredStopsGateway extends FakeGlobalTripGateway {
  final first = Completer<Result<List<TripStop>, Exception>>();
  final second = Completer<Result<List<TripStop>, Exception>>();
  final firstStarted = Completer<void>();
  final secondStarted = Completer<void>();
  final firstReturned = Completer<void>();
  final secondPublished = Completer<void>();
  var calls = 0;

  @override
  Future<Result<List<TripStop>, Exception>> listStops(String tripId) async {
    calls++;
    if (calls == 1) {
      firstStarted.complete();
      final result = await first.future;
      firstReturned.complete();
      return result;
    }
    secondStarted.complete();
    final result = await second.future;
    secondPublished.complete();
    return result;
  }
}

TripStop _stop(String id) => TripStop(
  id: id,
  tripId: 'trip-1',
  destinationId: 'destination-1',
  position: 0,
  localStartDate: null,
  localEndDate: null,
  timezone: null,
  visitKind: 'visit',
  createdBy: 'user-1',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  destination: null,
);
