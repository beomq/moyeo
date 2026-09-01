import 'dart:convert';
import 'dart:io';

const _userAgent = 'MoyeoBoundaryBuilder/1.0 (development data import)';
const _requestInterval = Duration(milliseconds: 1100);

const _cities = <_CitySpec>[
  _CitySpec('서울', 'Seoul, South Korea', 37.5665, 126.9780),
  _CitySpec('제주', 'Jeju City, Jeju-do, South Korea', 33.4996, 126.5312),
  _CitySpec('부산', 'Busan, South Korea', 35.1796, 129.0756),
  _CitySpec('도쿄', 'Tokyo, Japan', 35.6762, 139.6503),
  _CitySpec('오사카', 'Osaka, Japan', 34.6937, 135.5022),
  _CitySpec('후쿠오카', 'Fukuoka, Japan', 33.5902, 130.4017),
  _CitySpec('삿포로', 'Sapporo, Japan', 43.0618, 141.3545),
  _CitySpec('오키나와', 'Okinawa Prefecture, Japan', 26.2124, 127.6809),
  _CitySpec('가고시마', 'Kagoshima, Japan', 31.5968, 130.5571),
  _CitySpec('하와이', 'Honolulu, Hawaii, United States', 21.3069, -157.8583),
  _CitySpec('뉴욕', 'New York City, United States', 40.7128, -74.0060),
  _CitySpec(
    '로스앤젤레스',
    'Los Angeles, California, United States',
    34.0522,
    -118.2437,
  ),
  _CitySpec(
    '샌프란시스코',
    'San Francisco, California, United States',
    37.7749,
    -122.4194,
  ),
  _CitySpec('다낭', 'Da Nang, Vietnam', 16.0544, 108.2022),
  _CitySpec('하노이', 'Hanoi, Vietnam', 21.0278, 105.8342),
  _CitySpec('호치민', 'Ho Chi Minh City, Vietnam', 10.8231, 106.6297),
  _CitySpec('나트랑', 'Nha Trang, Vietnam', 12.2388, 109.1967),
  _CitySpec('타이베이', 'Taipei, Taiwan', 25.0330, 121.5654),
  _CitySpec('가오슝', 'Kaohsiung, Taiwan', 22.6273, 120.3014),
  _CitySpec('방콕', 'Bangkok, Thailand', 13.7563, 100.5018),
  _CitySpec('치앙마이', 'Chiang Mai, Thailand', 18.7883, 98.9853),
  _CitySpec('푸켓', 'Phuket, Thailand', 7.8804, 98.3923),
  _CitySpec('파리', 'Paris, France', 48.8566, 2.3522),
];

Future<void> main() async {
  final client = HttpClient()..userAgent = _userAgent;
  final boundaries = <String, List<_Point>>{};

  try {
    for (var index = 0; index < _cities.length; index++) {
      final city = _cities[index];
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': city.query,
        'format': 'geojson',
        'polygon_geojson': '1',
        'polygon_threshold': '0.005',
        'limit': '5',
      });
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode != HttpStatus.ok) {
        throw StateError('${city.name}: HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(body);
      final ring = _selectBoundaryRing(decoded, city);
      boundaries[city.name] = ring;
      stdout.writeln('${city.name}: ${ring.length} points');

      if (index < _cities.length - 1) {
        await Future<void>.delayed(_requestInterval);
      }
    }
  } finally {
    client.close(force: true);
  }

  final output = File('lib/core/map/city_boundary_data.dart');
  await output.parent.create(recursive: true);
  await output.writeAsString(_renderDart(boundaries));
}

List<_Point> _selectBoundaryRing(Object? decoded, _CitySpec city) {
  if (decoded is! Map<String, dynamic>) {
    throw StateError('${city.name}: invalid GeoJSON root');
  }
  final features = decoded['features'];
  if (features is! List) throw StateError('${city.name}: missing features');

  final candidates = <_BoundaryCandidate>[];
  for (final rawFeature in features) {
    if (rawFeature is! Map<String, dynamic>) continue;
    final properties = rawFeature['properties'];
    final geometry = rawFeature['geometry'];
    if (geometry is! Map<String, dynamic>) continue;
    final isBoundary =
        properties is Map<String, dynamic> &&
        properties['category'] == 'boundary';
    for (final ring in _outerRings(geometry)) {
      if (ring.length < 4 || !_contains(ring, city.latitude, city.longitude)) {
        continue;
      }
      candidates.add(
        _BoundaryCandidate(
          points: ring,
          isBoundary: isBoundary,
          area: _signedArea(ring).abs(),
        ),
      );
    }
  }

  if (candidates.isEmpty) {
    throw StateError('${city.name}: no polygon contains canonical center');
  }
  candidates.sort((left, right) {
    if (left.isBoundary != right.isBoundary) return left.isBoundary ? -1 : 1;
    return left.area.compareTo(right.area);
  });
  return candidates.first.points;
}

Iterable<List<_Point>> _outerRings(Map<String, dynamic> geometry) sync* {
  final type = geometry['type'];
  final coordinates = geometry['coordinates'];
  if (coordinates is! List) return;

  if (type == 'Polygon') {
    final ring = _parseRing(coordinates.isEmpty ? null : coordinates.first);
    if (ring != null) yield ring;
    return;
  }
  if (type == 'MultiPolygon') {
    for (final polygon in coordinates) {
      if (polygon is! List || polygon.isEmpty) continue;
      final ring = _parseRing(polygon.first);
      if (ring != null) yield ring;
    }
  }
}

List<_Point>? _parseRing(Object? rawRing) {
  if (rawRing is! List) return null;
  final points = <_Point>[];
  for (final rawPoint in rawRing) {
    if (rawPoint is! List || rawPoint.length < 2) return null;
    final longitude = rawPoint[0];
    final latitude = rawPoint[1];
    if (longitude is! num || latitude is! num) return null;
    points.add(_Point(latitude.toDouble(), longitude.toDouble()));
  }
  return points;
}

bool _contains(List<_Point> ring, double latitude, double longitude) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final current = ring[i];
    final previous = ring[j];
    final intersects =
        ((current.latitude > latitude) != (previous.latitude > latitude)) &&
        (longitude <
            (previous.longitude - current.longitude) *
                    (latitude - current.latitude) /
                    (previous.latitude - current.latitude) +
                current.longitude);
    if (intersects) inside = !inside;
  }
  return inside;
}

double _signedArea(List<_Point> ring) {
  var area = 0.0;
  for (var i = 0; i < ring.length; i++) {
    final current = ring[i];
    final next = ring[(i + 1) % ring.length];
    area +=
        current.longitude * next.latitude - next.longitude * current.latitude;
  }
  return area / 2;
}

String _renderDart(Map<String, List<_Point>> boundaries) {
  final buffer =
      StringBuffer()
        ..writeln('// GENERATED CODE - DO NOT EDIT BY HAND.')
        ..writeln('// Source: OpenStreetMap contributors via Nominatim.')
        ..writeln('// Simplification tolerance: 0.005 degrees.')
        ..writeln()
        ..writeln('class CityBoundaryPoint {')
        ..writeln('  final double latitude;')
        ..writeln('  final double longitude;')
        ..writeln()
        ..writeln('  const CityBoundaryPoint({')
        ..writeln('    required this.latitude,')
        ..writeln('    required this.longitude,')
        ..writeln('  });')
        ..writeln('}')
        ..writeln()
        ..writeln('class CityBoundaryDefinition {')
        ..writeln('  final CityBoundaryPoint center;')
        ..writeln('  final List<CityBoundaryPoint> boundaryPoints;')
        ..writeln()
        ..writeln('  const CityBoundaryDefinition({')
        ..writeln('    required this.center,')
        ..writeln('    required this.boundaryPoints,')
        ..writeln('  });')
        ..writeln('}')
        ..writeln()
        ..writeln(
          'const cityBoundaryDefinitions = <String, CityBoundaryDefinition>{',
        );

  for (final city in _cities) {
    final points = boundaries[city.name]!;
    buffer
      ..writeln("  '${city.name}': CityBoundaryDefinition(")
      ..writeln(
        '    center: CityBoundaryPoint(latitude: ${_number(city.latitude)}, longitude: ${_number(city.longitude)}),',
      )
      ..writeln('    boundaryPoints: [');
    for (final point in points) {
      buffer.writeln(
        '      CityBoundaryPoint(latitude: ${_number(point.latitude)}, longitude: ${_number(point.longitude)}),',
      );
    }
    buffer
      ..writeln('    ],')
      ..writeln('  ),');
  }
  buffer.writeln('};');
  return buffer.toString();
}

String _number(double value) {
  final fixed = value.toStringAsFixed(6);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

class _CitySpec {
  final String name;
  final String query;
  final double latitude;
  final double longitude;

  const _CitySpec(this.name, this.query, this.latitude, this.longitude);
}

class _Point {
  final double latitude;
  final double longitude;

  const _Point(this.latitude, this.longitude);
}

class _BoundaryCandidate {
  final List<_Point> points;
  final bool isBoundary;
  final double area;

  const _BoundaryCandidate({
    required this.points,
    required this.isBoundary,
    required this.area,
  });
}
