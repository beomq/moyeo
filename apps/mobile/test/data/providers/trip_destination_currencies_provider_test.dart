import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';

void main() {
  test('JP and VN stop metadata derives only JPY and VND', () {
    final currencies = deriveTripDestinationCurrencies(
      stops: [_stop('JP', 0), _stop('VN', 1), _stop('JP', 2)],
      countries: const [
        CountryOption(iso2: 'JP', nameEn: 'Japan', defaultCurrency: 'JPY'),
        CountryOption(iso2: 'VN', nameEn: 'Vietnam', defaultCurrency: 'VND'),
        CountryOption(
          iso2: 'US',
          nameEn: 'United States',
          defaultCurrency: 'USD',
        ),
      ],
    );

    expect(currencies, ['JPY', 'VND']);
  });

  test('JP and VN stops expose only JPY and VND in stop order', () async {
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'user-1', generation: 7),
        ),
        tripDestinationCurrenciesLoaderProvider.overrideWithValue(
          (_) async => Result.success(['JPY', 'VND', 'JPY']),
        ),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      tripDestinationCurrenciesProvider('trip-1').future,
    );

    expect(result.when(success: (value) => value, failure: (_) => <String>[]), [
      'JPY',
      'VND',
    ]);
  });

  test('empty stops stay empty instead of falling back to KRW', () async {
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
        ),
        tripDestinationCurrenciesLoaderProvider.overrideWithValue(
          (_) async => const Result.success([]),
        ),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      tripDestinationCurrenciesProvider('trip-1').future,
    );
    expect(
      result.when(success: (value) => value, failure: (_) => <String>['bad']),
      isEmpty,
    );
  });

  test('repository failures remain explicit Result failures', () async {
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
        ),
        tripDestinationCurrenciesLoaderProvider.overrideWithValue(
          (_) async => Result.failure(Exception('stops unavailable')),
        ),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      tripDestinationCurrenciesProvider('trip-1').future,
    );
    expect(result, isA<Failure<List<String>, Exception>>());
  });

  test('signed-out reads never invoke the trip loader', () async {
    var calls = 0;
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(null),
        tripDestinationCurrenciesLoaderProvider.overrideWithValue((_) async {
          calls += 1;
          return const Result.success(['JPY']);
        }),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      tripDestinationCurrenciesProvider('trip-1').future,
    );
    expect(calls, 0);
    expect(result, isA<Failure<List<String>, Exception>>());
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
