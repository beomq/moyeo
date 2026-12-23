import 'dart:developer' as developer;

import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

final class DestinationRepository {
  DestinationRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  Future<Result<List<CountryOption>, Exception>> listCountries() => _capture(
    () async {
      final response = await _client.rpc('list_curated_destination_countries');
      return _mapList(response, CountryOption.fromJson);
    },
  );

  Future<Result<List<CatalogCity>, Exception>> browseCities({
    required String? countryIso2,
    String? query,
    int? afterPopulation,
    String? afterCityId,
    int limit = 30,
  }) => _capture(() async {
    final response = await _client.rpc(
      'browse_curated_destinations',
      params: {
        'p_country_iso2': countryIso2,
        'p_query': query,
        'p_after_population': afterPopulation,
        'p_after_city_id': afterCityId,
        'p_limit': limit,
      },
    );
    return _mapList(response, CatalogCity.fromJson);
  });

  Future<Result<DestinationPage, Exception>> discoverDestinations({
    required String? countryIso2,
    String? query,
    List<Object?>? cursor,
    int limit = 30,
  }) => _capture(() async {
    final response = _map(
      await _client.rpc(
        'discover_destinations',
        params: {
          'p_country_iso2': countryIso2,
          'p_query': query,
          'p_cursor': cursor,
          'p_limit': limit,
        },
      ),
    );
    final rows = _mapList(response['rows'], CatalogCity.fromJson);
    final Object? next = response['next'];
    if (!response.containsKey('next') ||
        rows.length > limit ||
        (next != null &&
            (next is! List<Object?> || next.isEmpty || rows.length != limit))) {
      throw const FormatException('Invalid destination page');
    }
    return DestinationPage(
      rows: rows,
      next: next is List<Object?> ? List.unmodifiable(next) : null,
    );
  });

  Future<Result<List<CatalogCity>, Exception>> resolveDestinationIds(
    Iterable<String> cityIds,
  ) => _capture(() async {
    final cities = <CatalogCity>[];
    for (final batch in _cityBatches(cityIds)) {
      cities.addAll(await _resolveBatch(batch));
    }
    return cities;
  });

  Future<List<CatalogCity>> _resolveBatch(List<String> ids) async {
    final response = await _client.rpc(
      'resolve_destination_ids',
      params: {'p_city_ids': ids},
    );
    final cities = _mapList(
      response,
      (row) => CatalogCity.fromJson({...row, 'personal_visit_count': 0}),
    );
    return cities.where((city) => ids.contains(city.cityId)).toList();
  }

  Future<Result<String, Exception>> confirmCatalogDestination({
    required String tripId,
    required String cityId,
    required String countryIso2,
    String? providerPlaceId,
    String? rawLabel,
  }) => _confirmDestination(
    tripId: tripId,
    cityId: cityId,
    countryIso2: countryIso2,
    providerPlaceId: providerPlaceId,
    rawLabel: rawLabel,
    manualTimezone: null,
    resolutionSource: 'catalog',
  );

  Future<Result<String, Exception>> confirmCountryDestination({
    required String tripId,
    required String countryIso2,
  }) => _confirmDestination(
    tripId: tripId,
    cityId: null,
    countryIso2: countryIso2,
    providerPlaceId: null,
    rawLabel: null,
    manualTimezone: null,
    resolutionSource: 'manual',
  );

  Future<Result<String, Exception>> confirmUnresolvedDestination({
    required String tripId,
    required String countryIso2,
    required String rawLabel,
    required String resolutionSource,
    String? providerPlaceId,
    String? timezone,
  }) => _confirmDestination(
    tripId: tripId,
    cityId: null,
    countryIso2: countryIso2,
    providerPlaceId: providerPlaceId,
    rawLabel: rawLabel,
    manualTimezone: timezone,
    resolutionSource: resolutionSource,
  );

  Future<Result<String, Exception>> _confirmDestination({
    required String tripId,
    required String? cityId,
    required String countryIso2,
    required String? providerPlaceId,
    required String? rawLabel,
    required String? manualTimezone,
    required String resolutionSource,
  }) => _capture(() async {
    final response = await _client.rpc(
      'confirm_destination_identity',
      params: {
        'p_trip_id': tripId,
        'p_city_id': cityId,
        'p_country_iso2': countryIso2,
        'p_provider_place_id': providerPlaceId,
        'p_raw_label': rawLabel,
        'p_manual_timezone': manualTimezone,
        'p_resolution_source': resolutionSource,
      },
    );
    if (response is! String || !Uuid.isValidUUID(fromString: response)) {
      throw const FormatException(
        'confirm_destination_identity must return a UUID',
      );
    }
    return response;
  });

  Future<Result<List<TripStop>, Exception>> listStops(String tripId) =>
      _capture(() async {
        final response = await _client
            .from('trip_stops')
            .select('*,destination:destination_identities(*)')
            .eq('trip_id', tripId)
            .order('position', ascending: true)
            .order('id', ascending: true);
        final stops = response.map(TripStop.fromJson).toList(growable: false);
        return _projectCuratedCityNames(stops);
      });

  /// Projects current curated Korean names onto historical identity snapshots.
  ///
  /// A catalog result is authoritative only when its city ID exactly matches
  /// the snapshot city ID. Missing and failed lookups retain the saved snapshot
  /// label; this method never rewrites destination identities.
  Future<List<TripStop>> _projectCuratedCityNames(List<TripStop> stops) async {
    final ids = stops.map((s) => s.destination?.cityId).whereType<String>();
    final namesByCityId = <String, String>{};
    for (final batch in _cityBatches(ids)) {
      final result = await _capture(() => _resolveBatch(batch));
      result.when(
        success: (cities) {
          for (final city in cities) {
            namesByCityId[city.cityId] = city.name;
          }
        },
        failure:
            (error) => developer.log(
              'Keeping destination snapshot labels after a curated city lookup failed.',
              name: 'DestinationRepository',
              error: error,
            ),
      );
    }
    if (namesByCityId.isEmpty) return stops;
    return stops
        .map((stop) => _withProjectedCityName(stop, namesByCityId))
        .toList(growable: false);
  }

  Future<Result<TripStop, Exception>> upsertStop({
    required String? stopId,
    required String tripId,
    required String destinationId,
    required int position,
    required String? localStartDate,
    required String? localEndDate,
    required String? timezone,
    required String visitKind,
  }) => _capture(() async {
    final response = await _client.rpc(
      'upsert_trip_stop',
      params: {
        'p_stop_id': stopId,
        'p_trip_id': tripId,
        'p_destination_id': destinationId,
        'p_position': position,
        'p_local_start_date': localStartDate,
        'p_local_end_date': localEndDate,
        'p_timezone': timezone,
        'p_visit_kind': visitKind,
      },
    );
    return TripStop.fromJson(_map(response));
  });

  Future<Result<List<TripStop>, Exception>> reorderStops({
    required String tripId,
    required List<String> orderedStopIds,
  }) => _capture(() async {
    final response = await _client.rpc(
      'reorder_trip_stops',
      params: {'p_trip_id': tripId, 'p_ordered_stop_ids': orderedStopIds},
    );
    return _mapList(response, TripStop.fromJson);
  });

  Future<Result<void, Exception>> deleteStop(String stopId) =>
      _capture(() async {
        await _client
            .from('trip_stops')
            .delete()
            .eq('id', stopId)
            .select('id')
            .single();
      });
}

Iterable<List<String>> _cityBatches(Iterable<String> ids) sync* {
  final unique = ids.toSet().toList();
  for (var offset = 0; offset < unique.length; offset += 100) {
    yield unique.skip(offset).take(100).toList();
  }
}

TripStop _withProjectedCityName(
  TripStop stop,
  Map<String, String> namesByCityId,
) {
  final destination = stop.destination;
  final cityId = destination?.cityId;
  final name = cityId == null ? null : namesByCityId[cityId];
  if (destination == null || name == null || name == destination.cityName) {
    return stop;
  }
  return TripStop(
    id: stop.id,
    tripId: stop.tripId,
    destinationId: stop.destinationId,
    position: stop.position,
    localStartDate: stop.localStartDate,
    localEndDate: stop.localEndDate,
    timezone: stop.timezone,
    visitKind: stop.visitKind,
    createdBy: stop.createdBy,
    createdAt: stop.createdAt,
    updatedAt: stop.updatedAt,
    destination: DestinationIdentity(
      id: destination.id,
      scope: destination.scope,
      cityId: destination.cityId,
      countryIso2: destination.countryIso2,
      admin1Code: destination.admin1Code,
      admin1Name: destination.admin1Name,
      cityName: name,
      latitude: destination.latitude,
      longitude: destination.longitude,
      timezone: destination.timezone,
      resolutionSource: destination.resolutionSource,
      providerPlaceId: destination.providerPlaceId,
      rawLabel: destination.rawLabel,
      confirmedBy: destination.confirmedBy,
      confirmedAt: destination.confirmedAt,
    ),
  );
}

Future<Result<T, Exception>> _capture<T>(Future<T> Function() action) async {
  try {
    return Result.success(await action());
  } catch (error) {
    return Result.failure(
      error is Exception ? error : Exception(error.toString()),
    );
  }
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const FormatException('backend response must be an object');
}

List<T> _mapList<T>(Object? value, T Function(Map<String, dynamic>) decode) {
  if (value is! List) {
    throw const FormatException('backend response must be a list');
  }
  return value.map((item) => decode(_map(item))).toList(growable: false);
}
