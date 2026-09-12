import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:moyeo/core/util/result.dart';

/// One real country boundary from the bundled Natural Earth dataset.
@immutable
class WorldCountryGeometry {
  const WorldCountryGeometry({
    required this.iso2,
    required this.name,
    required this.polygons,
  });

  final String? iso2;
  final String name;
  final List<WorldPolygon> polygons;
}

/// A polygon's first ring is its exterior; subsequent rings are holes.
typedef WorldPolygon = List<List<WorldCoordinate>>;

@immutable
class WorldCoordinate {
  const WorldCoordinate(this.longitude, this.latitude);

  final double longitude;
  final double latitude;
}

/// Loads the static, public-domain Natural Earth country geometry.
///
/// Only successful parsing is cached. Asset and parsing failures remain
/// retryable and are returned through the repository boundary.
class WorldGeometryRepository {
  WorldGeometryRepository({
    AssetBundle? bundle,
    this.assetPath = 'assets/data/world_countries.geojson',
  }) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  final String assetPath;
  List<WorldCountryGeometry>? _cached;

  Future<Result<List<WorldCountryGeometry>, Exception>> loadCountries() async {
    final cached = _cached;
    if (cached != null) return Result.success(cached);
    try {
      final countries = await _loadCountries();
      _cached = countries;
      return Result.success(countries);
    } on FlutterError catch (error) {
      return Result.failure(Exception('세계지도 에셋을 불러오지 못했어요: ${error.message}'));
    } on FormatException catch (error) {
      return Result.failure(Exception('세계지도 데이터 형식 오류: $error'));
    } on Exception catch (error) {
      return Result.failure(Exception('세계지도 데이터 조회 실패: $error'));
    }
  }

  Future<List<WorldCountryGeometry>> _loadCountries() async {
    final source = await _bundle.loadString(assetPath);
    final decoded = jsonDecode(source);
    if (decoded is! Map || decoded['features'] is! List) {
      throw const FormatException('World geometry must be a FeatureCollection');
    }
    final countries = <WorldCountryGeometry>[];
    for (final rawFeature in decoded['features'] as List) {
      if (rawFeature is! Map) continue;
      final properties = rawFeature['properties'];
      final geometry = rawFeature['geometry'];
      if (properties is! Map || geometry is! Map) continue;
      final name = properties['name'];
      if (name is! String || name.isEmpty) continue;
      final rawIso2 = properties['iso2'];
      final iso2 =
          rawIso2 is String && rawIso2.length == 2
              ? rawIso2.toUpperCase()
              : null;
      final polygons = _decodeGeometry(geometry);
      if (polygons.isEmpty) continue;
      countries.add(
        WorldCountryGeometry(
          iso2: iso2,
          name: name,
          polygons: List.unmodifiable(polygons),
        ),
      );
    }
    if (countries.isEmpty) {
      throw const FormatException('World geometry contains no countries');
    }
    return List.unmodifiable(countries);
  }
}

List<WorldPolygon> _decodeGeometry(Map geometry) {
  final type = geometry['type'];
  final coordinates = geometry['coordinates'];
  if (coordinates is! List) return const [];
  return switch (type) {
    'Polygon' => [_decodePolygon(coordinates)],
    'MultiPolygon' => coordinates
        .whereType<List>()
        .map(_decodePolygon)
        .where((polygon) => polygon.isNotEmpty)
        .toList(growable: false),
    _ => const [],
  };
}

WorldPolygon _decodePolygon(List rawPolygon) => rawPolygon
    .whereType<List>()
    .map(
      (rawRing) => rawRing
          .whereType<List>()
          .where((point) => point.length >= 2)
          .map((point) {
            final longitude = point[0];
            final latitude = point[1];
            if (longitude is! num || latitude is! num) return null;
            return WorldCoordinate(longitude.toDouble(), latitude.toDouble());
          })
          .whereType<WorldCoordinate>()
          .toList(growable: false),
    )
    .where((ring) => ring.length >= 3)
    .toList(growable: false);
