import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/place_clock.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/destination_provider.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';

typedef TripDestinationCurrenciesLoader =
    Future<Result<List<String>, Exception>> Function(String tripId);

/// Override seam for tests and alternate destination data sources.
final tripDestinationCurrenciesLoaderProvider =
    Provider<TripDestinationCurrenciesLoader?>((_) => null);

/// The same ordered snapshot feeds weather, currencies and schedule setup.
/// The future itself is shared, not an AsyncValue retaining another viewer.
final tripStopsProvider = Provider.autoDispose
    .family<Future<Result<List<TripStop>, Exception>>, String>((ref, id) async {
      final viewer = ref.watch(currentWorkspaceViewerProvider);
      ref.watch(tripDestinationRevisionProvider(id));
      if (viewer == null) return Result.failure(Exception('로그인이 필요해요.'));
      var active = true;
      ref.onDispose(() => active = false);
      try {
        final result = await ref.watch(destinationProvider).listStops(id)
            .timeout(const Duration(seconds: 15));
        if (!active || ref.read(currentWorkspaceViewerProvider) != viewer) {
          return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
        }
        if (result case Success(:final value)) {
          final ids = <String>{};
          for (final stop in value) {
            if (stop.tripId != id || stop.id.isEmpty || !ids.add(stop.id) ||
                (stop.destination != null && stop.destination!.id != stop.destinationId)) {
              return Result.failure(Exception('도시 정보가 올바르지 않아요.'));
            }
          }
        }
        return result;
      } catch (_) {
        return Result.failure(Exception('도시를 불러오지 못했어요.'));
      }
    });

/// 여행하는 곳의 시계. 도시를 읽지 못하면 휴대폰의 시계다.
final placeClockProvider = FutureProvider.autoDispose
    .family<PlaceClock, String>((ref, tripId) async {
      final stops = await ref.watch(tripStopsProvider(tripId));
      return stops.when(success: PlaceClock.new, failure: (_) => PlaceClock.phone);
    });

/// Resolves destination currencies from the curated country metadata.
///
/// Currency order follows stop order and duplicates are removed. Missing or
/// malformed country currency metadata is omitted; an empty trip therefore
/// returns an empty list rather than an arbitrary base-currency fallback.
Future<Result<List<String>, Exception>> loadTripDestinationCurrencies({
  required DestinationRepository destinationRepository,
  required String tripId,
  Future<Result<List<TripStop>, Exception>>? stopsFuture,
}) async {
  final results = await Future.wait<Object>([
    stopsFuture ?? destinationRepository.listStops(tripId),
    destinationRepository.listCountries().timeout(const Duration(seconds: 15)),
  ]);
  final stopsResult = results[0] as Result<List<TripStop>, Exception>;
  final countriesResult = results[1] as Result<List<CountryOption>, Exception>;

  Exception? failure;
  List<TripStop>? stops;
  List<CountryOption>? countries;
  stopsResult.when(
    success: (value) => stops = value,
    failure: (exception) => failure = exception,
  );
  countriesResult.when(
    success: (value) => countries = value,
    failure: (exception) => failure ??= exception,
  );
  if (failure != null) return Result.failure(failure!);

  return Result.success(
    deriveTripDestinationCurrencies(stops: stops!, countries: countries!),
  );
}

List<String> deriveTripDestinationCurrencies({
  required List<TripStop> stops,
  required List<CountryOption> countries,
}) {
  final currencyByCountry = <String, String>{};
  for (final country in countries) {
    final currency = country.defaultCurrency?.trim().toUpperCase();
    if (currency != null && _isCurrencyCode(currency)) {
      currencyByCountry[country.iso2.trim().toUpperCase()] = currency;
    }
  }

  final ordered = <String>[];
  final seen = <String>{};
  for (final stop in stops) {
    final iso2 = stop.destination?.countryIso2.trim().toUpperCase();
    final currency = iso2 == null ? null : currencyByCountry[iso2];
    if (currency != null && seen.add(currency)) ordered.add(currency);
  }
  return List.unmodifiable(ordered);
}

final tripDestinationRevisionProvider = StateProvider.autoDispose
    .family<int, String>((_, __) => 0);

/// Call after a successful stop-set or stop-order mutation.
void invalidateTripDestinationCurrencies(Ref ref, String tripId) {
  final revision = ref.read(
    tripDestinationRevisionProvider(tripId).notifier,
  );
  revision.state += 1;
}

final tripDestinationCurrenciesProvider = FutureProvider.autoDispose
    .family<Result<List<String>, Exception>, String>((ref, tripId) async {
      final viewer = ref.watch(currentWorkspaceViewerProvider);
      ref.watch(tripDestinationRevisionProvider(tripId));
      if (viewer == null) return Result.failure(Exception('로그인이 필요해요.'));
      var active = true;
      ref.onDispose(() => active = false);
      final override = ref.watch(tripDestinationCurrenciesLoaderProvider);
      final result = await (override?.call(tripId) ??
          loadTripDestinationCurrencies(
            destinationRepository: ref.watch(destinationProvider),
            tripId: tripId,
            stopsFuture: ref.watch(tripStopsProvider(tripId)),
          ));
      if (!active || ref.read(currentWorkspaceViewerProvider) != viewer) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }
      return result.when(
        success:
            (values) => Result.success(
              List.unmodifiable({
                for (final value in values)
                  if (_isCurrencyCode(value.trim().toUpperCase()))
                    value.trim().toUpperCase(),
              }),
            ),
        failure: Result.failure,
      );
    });

bool _isCurrencyCode(String value) =>
    value.length == 3 &&
    value.codeUnits.every((unit) => unit >= 0x41 && unit <= 0x5A);
