import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/visit_map/visit_map_gateway.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';

final visitMapAccountKeyProvider = Provider<Object?>((ref) {
  final viewer = ref.watch(currentWorkspaceViewerProvider);
  return (viewer?.userId, viewer?.generation);
});

final visitMapControllerProvider =
    AutoDisposeNotifierProvider<VisitMapController, VisitMapState>(
      VisitMapController.new,
    );

class VisitMapController extends AutoDisposeNotifier<VisitMapState> {
  var _request = 0;
  var _disposed = false;

  @override
  VisitMapState build() {
    ref.watch(visitMapAccountKeyProvider);
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _request++;
    });
    Future.microtask(load);
    return const VisitMapState();
  }

  Future<void> load() async {
    final request = ++_request;
    if (_disposed) return;
    state = const VisitMapState();
    final gateway = ref.read(visitMapGatewayProvider);
    final summaryFuture = gateway.getSummary();
    final destinationsFuture = gateway.listAllDestinations();
    final countriesFuture = gateway.listCountries();
    final summaryResult = await summaryFuture;
    final destinationsResult = await destinationsFuture;
    final countriesResult = await countriesFuture;
    if (_disposed || request != _request) return;

    PersonalVisitSummary? summary;
    List<PersonalVisitDestination>? destinations;
    List<CountryOption>? countries;
    Exception? failure;
    summaryResult.when(
      success: (value) => summary = value,
      failure: (e) => failure = e,
    );
    destinationsResult.when(
      success: (value) => destinations = value,
      failure: (e) => failure ??= e,
    );
    countriesResult.when(
      success: (value) => countries = value,
      failure: (e) => failure ??= e,
    );
    if (failure != null ||
        summary == null ||
        destinations == null ||
        countries == null) {
      state = const VisitMapState(
        status: VisitMapLoadStatus.error,
        errorMessage: '방문 지도를 불러오지 못했어요.',
      );
      return;
    }

    final counts = <String, int>{
      for (final item in summary!.countries)
        if (item.visitCount > 0)
          item.countryIso2.toUpperCase(): item.visitCount,
    };
    final confirmedDestinations = destinations!
        .where(
          (destination) =>
              destination.visitKind == PersonalVisitKind.visited &&
              counts.containsKey(destination.countryIso2.toUpperCase()),
        )
        .toList(growable: false);
    state = VisitMapState(
      status: VisitMapLoadStatus.data,
      journeyCount: summary!.journeyCount,
      countryVisitCounts: Map.unmodifiable(counts),
      cityMarkers: _buildMarkers(summary!, confirmedDestinations),
      cities: List.unmodifiable(summary!.cities),
      countries: List.unmodifiable(countries!),
      destinations: List.unmodifiable(confirmedDestinations),
    );
  }
}

List<VisitMapMarker> _buildMarkers(
  PersonalVisitSummary summary,
  List<PersonalVisitDestination> destinations,
) {
  final snapshotsByCity = <String, PersonalVisitDestination>{};
  for (final destination in destinations) {
    final cityId = destination.cityId;
    final latitude = destination.latitude;
    final longitude = destination.longitude;
    if (cityId == null ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      continue;
    }
    snapshotsByCity.putIfAbsent(cityId, () => destination);
  }
  final markers = <VisitMapMarker>[];
  for (final city in summary.cities) {
    final snapshot = snapshotsByCity[city.cityId];
    if (city.visitCount <= 0 || snapshot == null) continue;
    markers.add(
      VisitMapMarker(
        countryIso2: city.countryIso2.toUpperCase(),
        cityId: city.cityId,
        label:
            snapshot.cityName?.trim().isNotEmpty == true
                ? snapshot.cityName!.trim()
                : city.cityId,
        latitude: snapshot.latitude!,
        longitude: snapshot.longitude!,
        visitCount: city.visitCount,
      ),
    );
  }
  return List.unmodifiable(markers);
}
