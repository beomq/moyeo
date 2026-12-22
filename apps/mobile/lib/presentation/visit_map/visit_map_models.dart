import 'package:flutter/foundation.dart';
import 'package:moyeo/core/util/country_name.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/personal_visit.dart';

@immutable
class VisitMapMarker {
  const VisitMapMarker({
    required this.countryIso2,
    required this.cityId,
    required this.label,
    required this.latitude,
    required this.longitude,
    required this.visitCount,
  });

  final String countryIso2;
  final String cityId;
  final String label;
  final double latitude;
  final double longitude;
  final int visitCount;
}

enum VisitMapLoadStatus { loading, data, error }

@immutable
class VisitMapState {
  const VisitMapState({
    this.status = VisitMapLoadStatus.loading,
    this.journeyCount = 0,
    this.countryVisitCounts = const {},
    this.countrySummaries = const [],
    this.cityMarkers = const [],
    this.cities = const [],
    this.countries = const [],
    this.destinations = const [],
    this.errorMessage,
  });

  final VisitMapLoadStatus status;
  final int journeyCount;
  final Map<String, int> countryVisitCounts;
  final List<PersonalVisitCountrySummary> countrySummaries;
  final List<VisitMapMarker> cityMarkers;
  final List<PersonalVisitCitySummary> cities;
  final List<CountryOption> countries;
  final List<PersonalVisitDestination> destinations;
  final String? errorMessage;

  int get cityCount => cities.length;

  String countryName(String iso2) {
    final normalized = iso2.toUpperCase();
    for (final country in countries) {
      if (country.iso2.toUpperCase() == normalized) {
        return country.displayName;
      }
    }
    return koreanCountryName(normalized);
  }

  PersonalVisitCountrySummary? countrySummary(String iso2) {
    final normalized = iso2.toUpperCase();
    for (final country in countrySummaries) {
      if (country.countryIso2.toUpperCase() == normalized) return country;
    }
    return null;
  }

  List<PersonalVisitCitySummary> citiesForCountry(String iso2) =>
      List.unmodifiable(
        cities.where(
          (city) => city.countryIso2.toUpperCase() == iso2.toUpperCase(),
        ),
      );

  List<VisitMapMarker> markersForCountry(String iso2) => List.unmodifiable(
    cityMarkers.where(
      (marker) => marker.countryIso2.toUpperCase() == iso2.toUpperCase(),
    ),
  );

}

@immutable
class VisitCountryState {
  const VisitCountryState({
    this.status = VisitMapLoadStatus.loading,
    this.journeys = const {},
    this.next,
  });

  final VisitMapLoadStatus status;
  final Map<String, List<PersonalVisitDestination>> journeys;
  final String? next;
}
