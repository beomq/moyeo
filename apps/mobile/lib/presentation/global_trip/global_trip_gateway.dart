import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/destination_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

/// Presentation boundary used by the global-trip notifiers.
/// Tests and host features can override [globalTripGatewayProvider] without
/// constructing a Supabase client.
abstract interface class GlobalTripGateway {
  Future<Result<List<CountryOption>, Exception>> listCountries();
  Future<Result<List<CatalogCity>, Exception>> browseCities({
    required String? countryIso2,
    String? query,
    int? afterPopulation,
    String? afterCityId,
    int limit,
  });
  Future<Result<String, Exception>> createTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  });
  Future<Result<String, Exception>> confirmDestination({
    required String tripId,
    required GlobalDestinationSelection selection,
  });
  Future<Result<String?, Exception>> acceptedRoleFor({
    required String tripId,
    required String userId,
  });
  Future<Result<List<TripStop>, Exception>> listStops(String tripId);
  Future<Result<TripStop, Exception>> upsertStop({
    required String? stopId,
    required String tripId,
    required String destinationId,
    required int position,
    required String? localStartDate,
    required String? localEndDate,
    required String? timezone,
  });
  Future<Result<List<TripStop>, Exception>> reorderStops({
    required String tripId,
    required List<String> orderedStopIds,
  });
  Future<Result<void, Exception>> deleteStop(String stopId);
}

final globalTripGatewayProvider = Provider<GlobalTripGateway>((ref) {
  return RepositoryGlobalTripGateway(
    destinations: ref.watch(destinationProvider),
    trips: ref.watch(tripRepositoryProvider),
  );
});

abstract interface class DestinationDiscoveryGateway
    implements GlobalTripGateway {
  Future<Result<DestinationPage, Exception>> discoverDestinations({
    required String? countryIso2,
    String? query,
    List<Object?>? cursor,
    int limit = 30,
  });

  Future<Result<List<CatalogCity>, Exception>> resolveDestinationIds(
    Iterable<String> cityIds,
  );
}

final class RepositoryGlobalTripGateway implements DestinationDiscoveryGateway {
  RepositoryGlobalTripGateway({
    required this.destinations,
    required this.trips,
  });

  final DestinationRepository destinations;
  final TripRepository trips;

  @override
  Future<Result<DestinationPage, Exception>> discoverDestinations({
    required String? countryIso2,
    String? query,
    List<Object?>? cursor,
    int limit = 30,
  }) => destinations.discoverDestinations(
    countryIso2: countryIso2,
    query: query,
    cursor: cursor,
    limit: limit,
  );

  @override
  Future<Result<List<CatalogCity>, Exception>> resolveDestinationIds(
    Iterable<String> cityIds,
  ) => destinations.resolveDestinationIds(cityIds);

  @override
  Future<Result<List<CountryOption>, Exception>> listCountries() =>
      destinations.listCountries();

  @override
  Future<Result<List<CatalogCity>, Exception>> browseCities({
    required String? countryIso2,
    String? query,
    int? afterPopulation,
    String? afterCityId,
    int limit = 30,
  }) => destinations.browseCities(
    countryIso2: countryIso2,
    query: query,
    afterPopulation: afterPopulation,
    afterCityId: afterCityId,
    limit: limit,
  );

  @override
  Future<Result<String, Exception>> createTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  }) => trips.createTripWithOwner(
    title: title,
    startDate: startDate,
    endDate: endDate,
    country: country,
    city: city,
    currency: currency,
  );

  @override
  Future<Result<String, Exception>> confirmDestination({
    required String tripId,
    required GlobalDestinationSelection selection,
  }) {
    final city = selection.city;
    if (city != null) {
      return destinations.confirmCatalogDestination(
        tripId: tripId,
        cityId: city.cityId,
        countryIso2: selection.countryIso2,
      );
    }
    if (selection.isCountryOnly) {
      return destinations.confirmCountryDestination(
        tripId: tripId,
        countryIso2: selection.countryIso2,
      );
    }
    return destinations.confirmUnresolvedDestination(
      tripId: tripId,
      countryIso2: selection.countryIso2,
      rawLabel: selection.rawLabel!,
      timezone: selection.timezone,
      resolutionSource: 'manual',
    );
  }

  @override
  Future<Result<String?, Exception>> acceptedRoleFor({
    required String tripId,
    required String userId,
  }) async {
    final result = await trips.listAcceptedTripMembers(tripId);
    return result.when(
      success: (members) {
        final matches = members.where(
          (member) => member.id == userId && member.status == 'accepted',
        );
        return Result.success(matches.firstOrNull?.role);
      },
      failure: Result.failure,
    );
  }

  @override
  Future<Result<List<TripStop>, Exception>> listStops(String tripId) =>
      destinations.listStops(tripId);

  @override
  Future<Result<TripStop, Exception>> upsertStop({
    required String? stopId,
    required String tripId,
    required String destinationId,
    required int position,
    required String? localStartDate,
    required String? localEndDate,
    required String? timezone,
  }) => destinations.upsertStop(
    stopId: stopId,
    tripId: tripId,
    destinationId: destinationId,
    position: position,
    localStartDate: localStartDate,
    localEndDate: localEndDate,
    timezone: timezone,
    visitKind: 'visit',
  );

  @override
  Future<Result<List<TripStop>, Exception>> reorderStops({
    required String tripId,
    required List<String> orderedStopIds,
  }) =>
      destinations.reorderStops(tripId: tripId, orderedStopIds: orderedStopIds);

  @override
  Future<Result<void, Exception>> deleteStop(String stopId) =>
      destinations.deleteStop(stopId);
}
