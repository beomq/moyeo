import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/destination_provider.dart';

class ExpenseCurrencyDefaults {
  const ExpenseCurrencyDefaults({
    required this.currencyByStopId,
    required this.orderedCurrencies,
  });

  final Map<String, String> currencyByStopId;
  final List<String> orderedCurrencies;

  String resolve({String? stopId, required String fallbackCurrency}) {
    final stopCurrency = stopId == null ? null : currencyByStopId[stopId];
    if (stopCurrency != null) return stopCurrency;
    return orderedCurrencies.firstOrNull ?? fallbackCurrency;
  }
}

ExpenseCurrencyDefaults deriveExpenseCurrencyDefaults({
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

  final byStop = <String, String>{};
  final ordered = <String>[];
  final seen = <String>{};
  for (final stop in stops) {
    final country = stop.destination?.countryIso2.trim().toUpperCase();
    final currency = country == null ? null : currencyByCountry[country];
    if (currency == null) continue;
    byStop[stop.id] = currency;
    if (seen.add(currency)) ordered.add(currency);
  }
  return ExpenseCurrencyDefaults(
    currencyByStopId: Map.unmodifiable(byStop),
    orderedCurrencies: List.unmodifiable(ordered),
  );
}

final expenseCurrencyDefaultsProvider = FutureProvider.autoDispose
    .family<Result<ExpenseCurrencyDefaults, Exception>, String>((
      ref,
      tripId,
    ) async {
      final viewer = ref.watch(currentWorkspaceViewerProvider);
      if (viewer == null) {
        return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
      }
      final repository = ref.watch(destinationProvider);
      final results = await Future.wait<Object>([
        repository.listStops(tripId),
        repository.listCountries(),
      ]);
      final currentViewer = ref.read(currentWorkspaceViewerProvider);
      if (currentViewer?.userId != viewer.userId ||
          currentViewer?.generation != viewer.generation) {
        return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
      }

      List<TripStop>? stops;
      List<CountryOption>? countries;
      Exception? failure;
      (results[0] as Result<List<TripStop>, Exception>).when(
        success: (value) => stops = value,
        failure: (error) => failure = error,
      );
      (results[1] as Result<List<CountryOption>, Exception>).when(
        success: (value) => countries = value,
        failure: (error) => failure ??= error,
      );
      if (failure != null) return Result.failure(failure!);
      return Result.success(
        deriveExpenseCurrencyDefaults(stops: stops!, countries: countries!),
      );
    });

bool _isCurrencyCode(String value) =>
    value.length == 3 &&
    value.codeUnits.every((unit) => unit >= 0x41 && unit <= 0x5A);
