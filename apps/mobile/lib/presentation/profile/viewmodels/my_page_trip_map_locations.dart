import 'dart:convert';

import 'package:moyeo/core/map/city_boundary_data.dart';
import 'package:moyeo/data/models/trip_models.dart';

export 'package:moyeo/core/map/city_boundary_data.dart' show CityBoundaryPoint;

class TripMapRecord {
  final String tripId;
  final String title;

  const TripMapRecord({required this.tripId, required this.title});
}

class TripMapRegion {
  final String cityName;
  final CityBoundaryPoint center;
  final List<CityBoundaryPoint> boundaryPoints;
  final List<TripMapRecord> trips;

  const TripMapRegion({
    required this.cityName,
    required this.center,
    required this.boundaryPoints,
    required this.trips,
  });

  int get visitCount => trips.length;
}

List<TripMapRegion> resolveMyPageTripMapRegions(
  List<TripWorkspace> workspaces,
) {
  final tripsByCity = <String, List<TripMapRecord>>{};
  for (final workspace in workspaces) {
    final city = _descriptionCity(workspace.trip.description);
    if (city == null || !cityBoundaryDefinitions.containsKey(city)) continue;
    tripsByCity
        .putIfAbsent(city, () => [])
        .add(
          TripMapRecord(tripId: workspace.trip.id, title: workspace.trip.title),
        );
  }
  return List.unmodifiable(
    tripsByCity.entries.map((entry) {
      final boundary = cityBoundaryDefinitions[entry.key]!;
      return TripMapRegion(
        cityName: entry.key,
        center: boundary.center,
        boundaryPoints: boundary.boundaryPoints,
        trips: List.unmodifiable(entry.value),
      );
    }),
  );
}

String? _descriptionCity(String description) {
  try {
    final decoded = jsonDecode(description);
    if (decoded is! Map<String, dynamic>) return null;
    final rawCity = decoded['city'];
    if (rawCity is! String) return null;
    final city = rawCity.trim();
    return city.isEmpty ? null : city;
  } catch (_) {
    return null;
  }
}
