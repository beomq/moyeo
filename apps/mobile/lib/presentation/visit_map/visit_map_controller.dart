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
        if (item.visitCount > 0 ||
            item.detailedJourneyCount > 0 ||
            item.hasLegacyQuickVisits)
          item.countryIso2.toUpperCase():
              item.detailedJourneyCount > 0 ? item.detailedJourneyCount : 1,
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
      countrySummaries: List.unmodifiable(summary!.countries),
      cityMarkers: _buildMarkers(summary!),
      cities: List.unmodifiable(summary!.cities),
      countries: List.unmodifiable(countries!),
      destinations: List.unmodifiable(confirmedDestinations),
    );
  }
}

String countryVisitLabel(PersonalVisitCountrySummary? country) {
  if (country == null) return '방문함';
  final count = country.detailedJourneyCount;
  if (count <= 0) {
    return country.hasLegacyQuickVisits ? '방문함 · 이전 기록 정리 필요' : '방문함';
  }
  final countLabel = '$count번의 여행';
  return country.hasLegacyQuickVisits
      ? '$countLabel · 이전 기록 정리 필요'
      : countLabel;
}

List<VisitMapMarker> _buildMarkers(PersonalVisitSummary summary) {
  final markers = <VisitMapMarker>[];
  for (final city in summary.cities) {
    final latitude = city.latitude;
    final longitude = city.longitude;
    if (city.visitCount <= 0 ||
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
    final cityName = city.cityName?.trim();
    markers.add(
      VisitMapMarker(
        countryIso2: city.countryIso2.toUpperCase(),
        cityId: city.cityId,
        label: cityName == null || cityName.isEmpty ? '도시 이름 없음' : cityName,
        latitude: latitude,
        longitude: longitude,
        visitCount: city.visitCount,
      ),
    );
  }
  return List.unmodifiable(markers);
}
