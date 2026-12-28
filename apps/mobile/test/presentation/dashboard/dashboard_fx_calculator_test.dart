import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';

import '../../support/golden_fonts.dart';
import '../global_trip/fake_global_trip_gateway.dart';

void main() {
  setUpAll(loadGoldenFonts);

  for (final fixture in const [
    (name: 'phone', size: Size(390, 844)),
    (name: 'tablet', size: Size(768, 1024)),
  ]) {
    testWidgets('searchable selector renders on ${fixture.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = fixture.size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: DashboardFxCalculatorCard(
                  state: TripDashboardState(
                    ratesLoading: false,
                    destinationCurrenciesLoading: false,
                    destinationCurrencies: ['JPY', 'VND'],
                    sourceCurrency: 'JPY',
                    targetCurrency: 'VND',
                    rates: {'KRW': 1, 'JPY': 0.11, 'VND': 18.2},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('100엔 = 910원'), findsOneWidget);
      await tester.tap(find.byType(DashboardFxCalculatorCard));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fx-source-currency')));
      await tester.pumpAndSettle();

      expect(find.text('통화 코드 검색'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byIcon(Icons.search_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'JPY'),
          matching: find.byIcon(Icons.check_circle_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'VND'),
          matching: find.byIcon(Icons.circle_outlined),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/dashboard_fx_selector_${fixture.name}.png'),
      );
    });
  }

  test(
    'kept-alive dashboard drops a removed stop currency after route mutation',
    () async {
      final gateway = FakeGlobalTripGateway();
      gateway.stops.addAll([_stop('CH', 0), _stop('IT', 1)]);
      final container = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
          globalTripGatewayProvider.overrideWithValue(gateway),
          tripDestinationCurrenciesLoaderProvider.overrideWithValue((_) async {
            final currencies = <String>[];
            for (final stop in gateway.stops) {
              final currency = switch (stop.destination?.countryIso2) {
                'CH' => 'CHF',
                'IT' => 'EUR',
                _ => null,
              };
              if (currency != null && !currencies.contains(currency)) {
                currencies.add(currency);
              }
            }
            return Result.success(currencies);
          }),
        ],
      );
      addTearDown(container.dispose);

      final initial = Completer<void>();
      final changed = Completer<void>();
      final dashboardSubscription = container.listen(
        tripDashboardViewModelProvider('trip-1'),
        (_, state) {
          if (state.destinationCurrencies case ['CHF', 'EUR']) {
            if (!initial.isCompleted) initial.complete();
          }
          if (state.destinationCurrencies case ['CHF']) {
            if (!changed.isCompleted) changed.complete();
          }
        },
        fireImmediately: true,
      );
      addTearDown(dashboardSubscription.close);
      await initial.future.timeout(
        const Duration(seconds: 2),
        onTimeout:
            () =>
                throw StateError(
                  'initial dashboard: ${container.read(tripDashboardViewModelProvider('trip-1'))}',
                ),
      );

      final routeLoaded = Completer<void>();
      final routeSubscription = container.listen(
        tripRouteEditorControllerProvider('trip-1'),
        (_, state) {
          if (!state.loading &&
              state.stops.length == 2 &&
              !routeLoaded.isCompleted) {
            routeLoaded.complete();
          }
        },
        fireImmediately: true,
      );
      addTearDown(routeSubscription.close);
      await routeLoaded.future.timeout(
        const Duration(seconds: 2),
        onTimeout:
            () =>
                throw StateError(
                  'route: ${container.read(tripRouteEditorControllerProvider('trip-1')).stops.length}',
                ),
      );

      await container
          .read(tripRouteEditorControllerProvider('trip-1').notifier)
          .remove(gateway.stops.last);
      await changed.future.timeout(
        const Duration(seconds: 2),
        onTimeout:
            () =>
                throw StateError(
                  'changed dashboard: ${container.read(tripDashboardViewModelProvider('trip-1'))}',
                ),
      );

      final state = container.read(tripDashboardViewModelProvider('trip-1'));
      expect(state.destinationCurrencies, ['CHF']);
      expect(state.sourceCurrency, 'CHF');
      expect(state.targetCurrency, 'CHF');
    },
  );

  test('changed destinations deterministically clear invalid selections', () {
    final normalized = normalizeDashboardCurrencySelection(
      currencies: const ['VND', 'THB'],
      sourceCurrency: 'JPY',
      targetCurrency: 'USD',
    );

    expect(normalized.source, 'VND');
    expect(normalized.target, 'THB');
  });

  testWidgets(
    'CNY trip and KRW profile form the pair, swap, and city-only choices',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: const Scaffold(
            body: DashboardFxCalculatorCard(
              state: TripDashboardState(
                ratesLoading: false,
                destinationCurrenciesLoading: false,
                destinationCurrencies: ['CNY', 'JPY', 'MAD'],
                sourceCurrency: 'CNY',
                targetCurrency: 'JPY',
                userBaseCurrency: 'KRW',
                rates: {'KRW': 1, 'CNY': 0.005, 'JPY': 0.11, 'MAD': 0.007},
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(DashboardFxCalculatorCard));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('fx-source-currency')),
          matching: find.text('CNY'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('fx-target-currency')),
          matching: find.text('KRW'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('fx-target-currency')));
      await tester.pumpAndSettle();
      expect(find.text('통화 코드 검색'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('fx-swap-currencies')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('fx-source-currency')),
          matching: find.text('KRW'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('fx-target-currency')),
          matching: find.text('CNY'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('fx-target-currency')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'CNY'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'JPY'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'MAD'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'KRW'), findsNothing);
      expect(find.widgetWithText(ListTile, 'USD'), findsNothing);

      await tester.tap(find.widgetWithText(ListTile, 'MAD'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('fx-target-currency')),
          matching: find.text('MAD'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('profile currency update changes only the profile side', (
    tester,
  ) async {
    Widget app(String profileCurrency) => MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: DashboardFxCalculatorCard(
          state: TripDashboardState(
            ratesLoading: false,
            destinationCurrenciesLoading: false,
            destinationCurrencies: const ['CNY', 'JPY'],
            sourceCurrency: 'CNY',
            targetCurrency: 'JPY',
            userBaseCurrency: profileCurrency,
            rates: const {'KRW': 1, 'USD': 0.0007, 'CNY': 0.005},
          ),
        ),
      ),
    );

    await tester.pumpWidget(app('KRW'));
    expect(find.text('1위안 = 200원'), findsOneWidget);
    await tester.pumpWidget(app('USD'));
    await tester.pump();
    expect(find.text('1위안 = 0.1400달러'), findsOneWidget);
    expect(find.text('1위안 = 200원'), findsNothing);
  });

  testWidgets('empty destinations explain unavailability', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: const Scaffold(
          body: DashboardFxCalculatorCard(
            state: TripDashboardState(
              ratesLoading: false,
              destinationCurrenciesLoading: false,
              destinationCurrencies: [],
              sourceCurrency: '',
              targetCurrency: '',
            ),
          ),
        ),
      ),
    );

    expect(find.text('목적지를 추가해 주세요'), findsOneWidget);
    await tester.tap(find.byType(DashboardFxCalculatorCard));
    await tester.pumpAndSettle();
    expect(find.text('환율 계산을 사용하려면 여행 목적지를 추가해 주세요.'), findsOneWidget);
  });

  testWidgets('missing source rate is unavailable, never treated as one', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: const Scaffold(
          body: DashboardFxCalculatorCard(
            state: TripDashboardState(
              ratesLoading: false,
              destinationCurrenciesLoading: false,
              destinationCurrencies: ['JPY', 'VND'],
              sourceCurrency: 'JPY',
              targetCurrency: 'VND',
              rates: {'VND': 18.2},
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(DashboardFxCalculatorCard));
    await tester.pumpAndSettle();
    expect(find.text('환율 정보 없음'), findsWidgets);
  });
}

TripStop _stop(String countryIso2, int position) => TripStop(
  id: 'stop-$position',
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
  destination: DestinationIdentity(
    id: 'destination-$position',
    scope: 'catalog',
    cityId: 'city-$position',
    countryIso2: countryIso2,
    admin1Code: null,
    admin1Name: null,
    cityName: 'City $position',
    latitude: null,
    longitude: null,
    timezone: null,
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'user-1',
    confirmedAt: '2026-09-12T00:00:00Z',
  ),
);
