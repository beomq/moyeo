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
    final generation = _request;
    Future.microtask(() {
      if (generation == _request) return load();
    });
    return const VisitMapState();
  }

  Future<void> load() async {
    final request = ++_request;
    if (_disposed) return;
    state = const VisitMapState();
    final gateway = ref.read(visitMapGatewayProvider);
    final summaryFuture = gateway.getSummary();
    final countriesFuture = gateway.listCountries();
    final summaryResult = await summaryFuture;
    final countriesResult = await countriesFuture;
    if (_disposed || request != _request) return;

    final summary = summaryResult.when(success: (value) => value, failure: (_) => null);
    if (summary == null) {
      state = const VisitMapState(
        status: VisitMapLoadStatus.error,
        errorMessage: '방문 지도를 불러오지 못했어요.',
      );
      return;
    }

    final countries = countriesResult.when(
      success: (value) => value,
      failure: (_) => const <CountryOption>[],
    );
    final visited = summary.countries.where((item) => item.visitCount > 0);
    final counts = <String, int>{
      for (final item in visited)
        item.countryIso2.toUpperCase():
            item.detailedJourneyCount > 0 ? item.detailedJourneyCount : 1,
    };
    final cities = summary.cities.where((city) =>
        city.visitCount > 0 && counts.containsKey(city.countryIso2.toUpperCase()));
    state = VisitMapState(
      status: VisitMapLoadStatus.data,
      journeyCount: summary.journeyCount,
      countryVisitCounts: Map.unmodifiable(counts),
      countrySummaries: List.unmodifiable(visited),
      cityMarkers: _buildMarkers(cities),
      cities: List.unmodifiable(cities),
      countries: List.unmodifiable(countries),
    );
  }
}

final visitCountryControllerProvider = AutoDisposeNotifierProviderFamily<
  VisitCountryController,
  VisitCountryState,
  String
>(VisitCountryController.new);

class VisitCountryController
    extends AutoDisposeFamilyNotifier<VisitCountryState, String> {
  var _request = 0;
  var _active = false;

  @override
  VisitCountryState build(String iso2) {
    final summary = ref.watch(visitMapControllerProvider).countrySummary(iso2);
    final generation = ++_request;
    ref.onDispose(() {
      _active = false;
      _request++;
    });
    _active = summary != null && summary.visitCount > 0 &&
        (!summary.hasLegacyQuickVisits || summary.detailedJourneyCount > 0);
    if (!_active) return const VisitCountryState(status: VisitMapLoadStatus.data);
    Future.microtask(() {
      if (generation == _request) return _fetch();
    });
    return const VisitCountryState();
  }

  Future<void> loadMore() async {
    if (!_active || state.status == VisitMapLoadStatus.loading ||
        (state.status == VisitMapLoadStatus.data && state.next == null)) {
      return;
    }
    await _fetch();
  }

  Future<void> _fetch() async {
    if (!_active) return;
    final request = ++_request;
    final previous = state;
    state = VisitCountryState(journeys: previous.journeys, next: previous.next);
    final fetch = ref.read(visitMapGatewayProvider).getCountryPage;
    final page = await fetch?.call(arg, afterJourneyId: previous.next);
    if (!_active || request != _request) return;
    final result = page?.when(success: (value) => value, failure: (_) => null);
    if (result == null) {
      state = VisitCountryState(
        status: VisitMapLoadStatus.error,
        journeys: previous.journeys,
        next: previous.next,
      );
      return;
    }
    state = VisitCountryState(
      status: VisitMapLoadStatus.data,
      journeys: Map.unmodifiable({...previous.journeys, ...result.journeys}),
      next: result.next,
    );
  }
}

String countryVisitLabel(PersonalVisitCountrySummary? country) {
  if (country == null || country.visitCount <= 0) return '방문 기록 없음';
  final count = country.detailedJourneyCount;
  if (count <= 0) {
    return country.hasLegacyQuickVisits ? '방문함 · 이전 기록 정리 필요' : '방문함';
  }
  final countLabel = '$count번의 여행';
  return country.hasLegacyQuickVisits
      ? '$countLabel · 이전 기록 정리 필요'
      : countLabel;
}

List<VisitMapMarker> _buildMarkers(Iterable<PersonalVisitCitySummary> cities) {
  final markers = <VisitMapMarker>[];
  for (final city in cities) {
    final latitude = city.latitude;
    final longitude = city.longitude;
    if (latitude == null ||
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
