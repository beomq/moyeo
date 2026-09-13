import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

class FakeGlobalTripGateway implements GlobalTripGateway {
  final countries = const [
    CountryOption(iso2: 'CH', nameEn: 'Switzerland', defaultCurrency: 'CHF'),
    CountryOption(iso2: 'IT', nameEn: 'Italy', defaultCurrency: 'EUR'),
  ];
  final citiesByCountry = <String, List<CatalogCity>>{
    'CH': [city(id: 'zurich', country: 'CH', name: 'Zurich', visits: 2)],
    'IT': [city(id: 'milan', country: 'IT', name: 'Milan', visits: 1)],
  };
  final pageTwoByCountry = <String, List<CatalogCity>>{};
  final browseCalls = <BrowseCitiesCall>[];

  int createCalls = 0;
  String? createdCurrency;
  int upsertCalls = 0;
  int acceptedRoleCalls = 0;
  int reorderCalls = 0;
  int deleteCalls = 0;
  int? failUpsertCallOnce;
  String? acceptedRole = 'editor';
  final stops = <TripStop>[];

  @override
  Future<Result<List<CountryOption>, Exception>> listCountries() async =>
      Result.success(countries);

  @override
  Future<Result<List<CatalogCity>, Exception>> browseCities({
    required String? countryIso2,
    String? query,
    int? afterPopulation,
    String? afterCityId,
    int limit = 30,
  }) async {
    browseCalls.add(
      BrowseCitiesCall(
        countryIso2: countryIso2,
        query: query,
        afterPopulation: afterPopulation,
        afterCityId: afterCityId,
      ),
    );
    final values =
        afterCityId == null
            ? countryIso2 == null
                ? citiesByCountry.values.expand((cities) => cities).toList()
                : citiesByCountry[countryIso2] ?? const []
            : countryIso2 == null
            ? pageTwoByCountry.values.expand((cities) => cities).toList()
            : pageTwoByCountry[countryIso2] ?? const [];
    if (query == null) return Result.success(values.take(limit).toList());
    return Result.success(
      values
          .where(
            (city) => city.name.toLowerCase().contains(query.toLowerCase()),
          )
          .toList(),
    );
  }

  @override
  Future<Result<String, Exception>> createTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  }) async {
    createCalls++;
    createdCurrency = currency;
    return const Result.success('trip-1');
  }

  @override
  Future<Result<String, Exception>> confirmDestination({
    required String tripId,
    required GlobalDestinationSelection selection,
  }) async => Result.success(identity(selection).id);

  @override
  Future<Result<String?, Exception>> acceptedRoleFor({
    required String tripId,
    required String userId,
  }) async {
    acceptedRoleCalls++;
    return Result.success(acceptedRole);
  }

  @override
  Future<Result<List<TripStop>, Exception>> listStops(String tripId) async =>
      Result.success(List.of(stops));

  @override
  Future<Result<TripStop, Exception>> upsertStop({
    required String? stopId,
    required String tripId,
    required String destinationId,
    required int position,
    required String? localStartDate,
    required String? localEndDate,
    required String? timezone,
  }) async {
    upsertCalls++;
    if (failUpsertCallOnce == upsertCalls) {
      return Result.failure(Exception('구간 저장 실패'));
    }
    final existing = stops.indexWhere((item) => item.id == stopId);
    final destination = DestinationIdentity(
      id: destinationId,
      scope: 'city',
      cityId: destinationId,
      countryIso2: destinationId == 'milan' ? 'IT' : 'CH',
      admin1Code: null,
      admin1Name: null,
      cityName: destinationId == 'milan' ? 'Milan' : 'Zurich',
      latitude: null,
      longitude: null,
      timezone: timezone,
      resolutionSource: 'catalog',
      providerPlaceId: null,
      rawLabel: null,
      confirmedBy: null,
      confirmedAt: '2026-01-01T00:00:00Z',
    );
    final stop = TripStop(
      id: stopId ?? 'stop-${stops.length + 1}',
      tripId: tripId,
      destinationId: destinationId,
      position: position,
      localStartDate: localStartDate,
      localEndDate: localEndDate,
      timezone: timezone,
      visitKind: 'visit',
      createdBy: 'user-1',
      createdAt: '2026-01-01T00:00:00Z',
      updatedAt: '2026-01-01T00:00:00Z',
      destination: destination,
    );
    if (existing >= 0) {
      stops[existing] = stop;
    } else {
      stops.add(stop);
    }
    return Result.success(stop);
  }

  @override
  Future<Result<List<TripStop>, Exception>> reorderStops({
    required String tripId,
    required List<String> orderedStopIds,
  }) async {
    reorderCalls++;
    final byId = {for (final stop in stops) stop.id: stop};
    final reordered = [for (final id in orderedStopIds) byId[id]!];
    stops
      ..clear()
      ..addAll(reordered);
    return Result.success(List.of(stops));
  }

  @override
  Future<Result<void, Exception>> deleteStop(String stopId) async {
    deleteCalls++;
    stops.removeWhere((stop) => stop.id == stopId);
    return const Result.success(null);
  }
}

class BrowseCitiesCall {
  const BrowseCitiesCall({
    required this.countryIso2,
    required this.query,
    required this.afterPopulation,
    required this.afterCityId,
  });

  final String? countryIso2;
  final String? query;
  final int? afterPopulation;
  final String? afterCityId;
}

CatalogCity city({
  required String id,
  required String country,
  required String name,
  int visits = 0,
  String? timezoneScope,
}) => CatalogCity(
  cityId: id,
  countryIso2: country,
  admin1Code: null,
  admin1Name: null,
  name: name,
  nameAscii: name,
  latitude: 0,
  longitude: 0,
  timezone: country == 'IT' ? 'Europe/Rome' : 'Europe/Zurich',
  population: 100,
  personalVisitCount: visits,
  nextAfterPopulation: 100,
  nextAfterCityId: id,
  defaultCurrency:
      country == 'IT'
          ? 'EUR'
          : country == 'CH'
          ? 'CHF'
          : null,
  timezoneScope: timezoneScope,
);

DestinationIdentity identity(GlobalDestinationSelection selection) =>
    DestinationIdentity(
      id: selection.city?.cityId ?? selection.key,
      scope:
          selection.isCatalogCity
              ? 'city'
              : selection.isCountryOnly
              ? 'country'
              : 'unresolved',
      cityId: selection.city?.cityId,
      countryIso2: selection.countryIso2,
      admin1Code: null,
      admin1Name: null,
      cityName: selection.city?.name,
      latitude: null,
      longitude: null,
      timezone: selection.timezone,
      resolutionSource: selection.isCatalogCity ? 'catalog' : 'manual',
      providerPlaceId: null,
      rawLabel: selection.rawLabel,
      confirmedBy: null,
      confirmedAt: '2026-01-01T00:00:00Z',
    );
