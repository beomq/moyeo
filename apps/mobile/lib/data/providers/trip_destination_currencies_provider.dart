import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    Provider<TripDestinationCurrenciesLoader>((ref) {
      final repository = ref.watch(destinationProvider);
      return (tripId) => loadTripDestinationCurrencies(
        destinationRepository: repository,
        tripId: tripId,
      );
    });

/// Resolves destination currencies from the curated country metadata.
///
/// Currency order follows stop order and duplicates are removed. Missing or
/// malformed country currency metadata is omitted; an empty trip therefore
/// returns an empty list rather than an arbitrary base-currency fallback.
Future<Result<List<String>, Exception>> loadTripDestinationCurrencies({
  required DestinationRepository destinationRepository,
  required String tripId,
}) async {
  final results = await Future.wait<Object>([
    destinationRepository.listStops(tripId),
    destinationRepository.listCountries(),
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

final _tripDestinationCurrenciesRevisionProvider = StateProvider.autoDispose
    .family<int, String>((_, __) => 0);

/// Call after a successful stop-set or stop-order mutation.
void invalidateTripDestinationCurrencies(Ref ref, String tripId) {
  final revision = ref.read(
    _tripDestinationCurrenciesRevisionProvider(tripId).notifier,
  );
  revision.state += 1;
}

final class _ViewerTripDestinationCurrenciesKey {
  const _ViewerTripDestinationCurrenciesKey({
    required this.userId,
    required this.generation,
    required this.tripId,
    required this.revision,
  });

  final String userId;
  final int generation;
  final String tripId;
  final int revision;

  @override
  bool operator ==(Object other) =>
      other is _ViewerTripDestinationCurrenciesKey &&
      other.userId == userId &&
      other.generation == generation &&
      other.tripId == tripId &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(userId, generation, tripId, revision);
}

final _viewerTripDestinationCurrenciesProvider = FutureProvider.autoDispose
    .family<
      Result<List<String>, Exception>,
      _ViewerTripDestinationCurrenciesKey
    >((ref, key) async {
      final result = await ref.watch(tripDestinationCurrenciesLoaderProvider)(
        key.tripId,
      );
      final viewer = ref.read(currentWorkspaceViewerProvider);
      if (viewer?.userId != key.userId ||
          viewer?.generation != key.generation) {
        return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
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

/// Trip-only public boundary. The active account and auth generation are
/// derived centrally so cached destination choices cannot cross accounts.
final AutoDisposeFutureProviderFamily<Result<List<String>, Exception>, String>
tripDestinationCurrenciesProvider = FutureProvider.autoDispose
    .family<Result<List<String>, Exception>, String>((ref, tripId) {
      final viewer = ref.watch(currentWorkspaceViewerProvider);
      final revision = ref.watch(
        _tripDestinationCurrenciesRevisionProvider(tripId),
      );
      if (viewer == null) {
        return Future.value(Result.failure(Exception('로그인 세션이 만료되었습니다.')));
      }
      return ref.watch(
        _viewerTripDestinationCurrenciesProvider(
          _ViewerTripDestinationCurrenciesKey(
            userId: viewer.userId,
            generation: viewer.generation,
            tripId: tripId,
            revision: revision,
          ),
        ).future,
      );
    });
