import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_models.dart';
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
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_screen.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_state.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

import 'fake_global_trip_gateway.dart';

void main() {
  test(
    'city selections persist across country and search changes in order',
    () async {
      final gateway = FakeGlobalTripGateway();
      gateway.citiesByCountry['CH'] = [
        city(id: 'zurich', country: 'CH', name: 'Zurich', visits: 2),
        for (var index = 1; index <= 30; index++)
          city(id: 'ch-$index', country: 'CH', name: 'Swiss place $index'),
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
      expect(
        container.read(globalCityPickerControllerProvider).hasMore,
        isFalse,
      );
      controller.setQuery('e');
      await controller.search();
      expect(
        container.read(globalCityPickerControllerProvider).cities,
        hasLength(30),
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
      expect(state.selections.map((item) => item.countryName), ['스위스', '이탈리아']);
      expect(state.selections.map((item) => item.defaultCurrency), [
        'CHF',
        'EUR',
      ]);
      expect(state.cities.single.name, 'Milan');
    },
  );

  test(
    'nonblank city search uses the global catalog after country choice',
    () async {
      final gateway = FakeGlobalTripGateway();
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
      controller.setQuery('Milan');
      await controller.search();

      final state = container.read(globalCityPickerControllerProvider);
      expect(state.cities.map((city) => city.name), ['Milan']);
      expect(gateway.discoveryCalls.last.countryIso2, isNull);
      expect(gateway.discoveryCalls.last.query, 'Milan');
    },
  );

  test(
    'exact Korean, English, and ISO country search stays country-filtered',
    () async {
      final gateway = FakeGlobalTripGateway();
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
      for (final query in ['이탈리아', 'Italy', 'it']) {
        controller.setQuery(query);
        await controller.search();

        final state = container.read(globalCityPickerControllerProvider);
        expect(state.activeCountryIso2, 'IT');
        expect(state.cities.map((city) => city.name), ['Milan']);
        expect(gateway.discoveryCalls.last.countryIso2, 'IT');
        expect(gateway.discoveryCalls.last.query, isNull);
      }
    },
  );

  test('pagination retains submitted query when the draft changes', () async {
    final gateway = FakeGlobalTripGateway();
    gateway.citiesByCountry['CH'] = [
      for (var index = 0; index < 30; index++)
        city(id: 'match-$index', country: 'CH', name: 'Match $index'),
    ];
    gateway.pageTwoByCountry['CH'] = [
      city(id: 'match-next', country: 'CH', name: 'Match next'),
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
    controller.setQuery('Match');
    await controller.search();
    controller.setQuery('Unsubmitted');
    await controller.loadMore();

    expect(gateway.discoveryCalls.last.countryIso2, isNull);
    expect(gateway.discoveryCalls.last.query, 'Match');
    expect(
      container.read(globalCityPickerControllerProvider).cities.last.name,
      'Match next',
    );
  });

  test(
    'catalog selection omits representative timezone but retains locality and legacy',
    () {
      final representative = GlobalDestinationSelection.catalog(
        city(
          id: 'broad-region',
          country: 'CH',
          name: 'Broad region',
          timezoneScope: 'representative_point',
        ),
      );
      final locality = GlobalDestinationSelection.catalog(
        city(
          id: 'zurich',
          country: 'CH',
          name: 'Zurich',
          timezoneScope: 'locality',
        ),
      );
      final legacy = GlobalDestinationSelection.catalog(
        city(id: 'legacy', country: 'CH', name: 'Legacy city'),
      );

      expect(representative.timezone, isNull);
      expect(locality.timezone, 'Europe/Zurich');
      expect(legacy.timezone, 'Europe/Zurich');
    },
  );

  test(
    'country-only and manual picker selections carry country currency',
    () async {
      final gateway = FakeGlobalTripGateway();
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
      controller.addCountryOnly(allowMultiple: true);
      controller.addUnresolved('Lucerne', null, allowMultiple: true);

      expect(
        container
            .read(globalCityPickerControllerProvider)
            .selections
            .map((selection) => selection.defaultCurrency),
        ['CHF', 'CHF'],
      );
    },
  );

  test(
    'new trip uses profile currency regardless of destination order',
    () async {
      final gateway = FakeGlobalTripGateway();
      final container = ProviderContainer(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(gateway),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
          profileViewModelProvider.overrideWith(_UsdProfileViewModel.new),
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
      const swiss = GlobalDestinationSelection.countryOnly(
        countryIso2: 'CH',
        countryName: 'Switzerland',
        defaultCurrency: 'CHF',
      );
      const italian = GlobalDestinationSelection.countryOnly(
        countryIso2: 'IT',
        countryName: 'Italy',
        defaultCurrency: 'EUR',
      );

      expect(
        container.read(globalTripCreateControllerProvider).currency,
        'USD',
      );
      controller.setDestinations([italian, swiss]);
      expect(
        container.read(globalTripCreateControllerProvider).currency,
        'USD',
      );
      controller.setTitle('Europe');
      controller.setDates(
        DateTimeRangeValue(DateTime(2026, 6, 1), DateTime(2026, 6, 9)),
      );
      await controller.submit();

      expect(gateway.createdCurrency, 'USD');
    },
  );

  testWidgets('trip creation does not expose settlement currency', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
          currentWorkspaceViewerProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const GlobalTripCreateScreen(),
        ),
      ),
    );

    expect(find.byKey(const Key('trip-currency')), findsNothing);
    expect(find.textContaining('정산 기준 통화'), findsNothing);
  });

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
    expect(gateway.createdCurrency, 'KRW');
    expect(state.completedStopCount, 1);
    expect(state.pendingDestinationId, 'milan');

    controller.setDestinations([
      const GlobalDestinationSelection.countryOnly(
        countryIso2: 'IT',
        countryName: 'Italy',
        defaultCurrency: 'EUR',
      ),
    ]);
    expect(
      container.read(globalTripCreateControllerProvider).currency,
      'KRW',
      reason: 'partial create retries must keep the creation inputs frozen',
    );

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

      expect(find.text('스위스'), findsOneWidget);
      expect(find.text('Zurich'), findsOneWidget);
      expect(find.text('다녀옴 2회'), findsOneWidget);
      await tester.tap(find.text('Zurich'));
      await tester.pump();
      expect(find.text('선택한 도시 1곳 추가'), findsOneWidget);
      expect(find.textContaining('Zurich · CH ×'), findsOneWidget);
    },
  );

  testWidgets('global results label each city with its Korean country', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
          currentWorkspaceViewerProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const GlobalCityPickerScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Milan');
    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();

    expect(find.text('여행지'), findsOneWidget);
    expect(find.text('이탈리아 · IT'), findsOneWidget);
  });

  testWidgets(
    'route editor performs a bounded calendar and timezone form save',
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
            currentUserTripWorkspaceProvider.overrideWith(_RouteWorkspace.new),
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

      await tester.enterText(
        find.byKey(const Key('stop-timezone')),
        'Europe/Zurich',
      );
      await tester.tap(find.byKey(const Key('save-stop-edit')));
      await tester.pumpAndSettle();

      expect(find.text('2026-06-04 - 2026-06-07'), findsOneWidget);
      expect(gateway.stops.single.localStartDate, '2026-06-04');
      expect(gateway.stops.single.localEndDate, '2026-06-07');
      expect(gateway.stops.single.timezone, 'Europe/Zurich');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TripRouteEditorScreen)),
      );
      final route = tripRouteEditorControllerProvider('trip-1');
      await container.read(route.notifier).addAll([
        GlobalDestinationSelection.catalog(
          gateway.citiesByCountry['IT']!.single,
        ),
        selection,
      ]);
      container.read(_currentTrip.notifier).state = _routeWorkspace.trip
          .copyWith(title: '새 제목', description: '{"treasurerId":"user-2"}');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('구간 수정').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-stop-edit')));
      await tester.pumpAndSettle();
      final stops = container.read(route).stops;
      expect(stops.map((s) => s.destination?.cityId), [
        'zurich',
        'milan',
        'zurich',
      ]);
      expect(stops.map((s) => s.position), [0, 1, 2]);
      expect(stops.map((s) => s.localStartDate), ['2026-06-04', null, null]);
      expect(stops.map((s) => s.localEndDate), ['2026-06-07', null, null]);
      expect(stops.map((s) => s.id).toSet(), hasLength(3));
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
    for (final icon in [Icons.edit_calendar_outlined, Icons.delete_outline]) {
      final button = find.byIcon(icon);
      expect(
        tester.widget<Icon>(button).color,
        AppColors.of(tester.element(button)).textLight,
      );
    }
  });
}

final _currentTrip = StateProvider((_) => _routeWorkspace.trip);

class _RouteWorkspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) => TripWorkspaceState.success(
    _routeWorkspace.copyWith(trip: ref.watch(_currentTrip)),
  );
}

class _UsdProfileViewModel extends ProfileViewModel {
  @override
  ProfileState build() => const ProfileState.success(
    UserProfile(
      id: 'user-1',
      email: 'user@example.com',
      name: 'User',
      avatarUrl: null,
      createdAt: '2026-01-01T00:00:00Z',
      baseCurrency: 'USD',
    ),
  );
}

const _routeWorkspace = TripWorkspace(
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
