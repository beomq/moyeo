part of 'country_visit_map.dart';

// Geometry lists are immutable repository snapshots. Keep only public
// boundary projections here, never a viewport derived from personal points.
final _landCache = <(List<WorldCountryGeometry>, Size, String?), _Projection>{};
@visibleForTesting
int projectedPathBuilds = 0;

_Projection? _projectMap(
  List<WorldCountryGeometry> countries,
  Size size,
  String? selection,
  List<VisitMapMarker> markers,
) {
  final iso = selection?.toUpperCase();
  final key = (countries, size, iso);
  final cached = _landCache.remove(key);
  if (cached != null) {
    _landCache[key] = cached;
    return cached.framePins(iso, markers);
  }
  final points = [
    if (iso != null)
      for (final country in countries)
        if (country.iso2 == iso)
          for (final polygon in country.polygons)
            for (final ring in polygon) ...ring,
  ];
  if (iso != null && points.isEmpty) {
    final pins = [
      for (final marker in markers)
        if (marker.countryIso2 == iso &&
            marker.visitCount > 0 &&
            marker.latitude.abs() <= 90 &&
            marker.longitude.abs() <= 180)
          WorldCoordinate(marker.longitude, marker.latitude),
    ];
    if (pins.isEmpty) return null;
    return _Projection(_WorldViewport.fit(pins, size, pins: true), const []);
  }
  final viewport =
      iso == null
          ? _WorldViewport.global(size)
          : _WorldViewport.fit(points, size);
  final land = <({String? iso2, List<_ProjectedPolygon> polygons})>[];
  for (final country in countries) {
    final polygons = <_ProjectedPolygon>[];
    for (final polygon in country.polygons) {
      final shape = _polygonPath(polygon, viewport);
      assert(() {
        projectedPathBuilds++;
        return true;
      }());
      polygons.add(shape);
    }
    if (polygons.isNotEmpty) land.add((iso2: country.iso2, polygons: polygons));
  }
  if (_landCache.length >= 6) _landCache.remove(_landCache.keys.first);
  final base = _landCache[key] = _Projection(viewport, land);
  return base.framePins(iso, markers);
}

class _ProjectedPolygon {
  _ProjectedPolygon(this.path, this.bounds, this.edges);
  final Path path;
  final Rect bounds;
  final List<(Offset, Offset)> edges;

  double distance(Offset point) {
    var best = double.infinity;
    for (final (start, end) in edges) {
      final d = _distanceToSegment(point, start, end);
      if (d < best) best = d;
    }
    return best;
  }
}

class _Projection {
  _Projection(
    this.viewport,
    this.land, {
    this.factor = 1,
    this.origin = Offset.zero,
  });
  final _WorldViewport viewport;
  final List<({String? iso2, List<_ProjectedPolygon> polygons})> land;
  final double factor;
  final Offset origin;

  Offset project(VisitMapMarker marker) =>
      origin + viewport.project(marker.longitude, marker.latitude) * factor;

  // Small islands (e.g. Okinawa) may lie outside the simplified outline.
  // Fit them without inserting private coordinates into any cache key/value.
  _Projection framePins(String? iso, List<VisitMapMarker> markers) {
    if (iso == null) return this;
    final size = viewport.size;
    var extent = Offset.zero & size;
    for (final marker in markers) {
      if (marker.countryIso2 != iso) continue;
      final point = project(marker);
      if (point.isFinite) {
        extent = extent.expandToInclude(
          Rect.fromCircle(center: point, radius: 30),
        );
      }
    }
    if (extent.size == size) return this;
    final fit = (size.width / extent.width).clamp(
      0.0,
      size.height / extent.height,
    );
    return _Projection(
      viewport,
      land,
      factor: fit,
      origin: size.center(Offset.zero) - extent.center * fit,
    );
  }

  String? hit(
    Offset point, {
    required Set<String>? visited,
    required double scale,
    double radius = 22,
  }) {
    point = (point - origin) / factor;
    scale *= factor;
    if (!scale.isFinite || scale <= 0 || !point.isFinite) return null;
    final distances = <String, double>{};
    String? direct;
    for (final country in land.reversed) {
      final iso = country.iso2;
      final eligible =
          iso != null && (visited == null || visited.contains(iso));
      for (final polygon in country.polygons) {
        if (!polygon.bounds.inflate((radius + 8) / scale).contains(point)) {
          continue;
        }
        final distance = polygon.distance(point) * scale;
        if (distance < .0001 || polygon.path.contains(point)) {
          if (!eligible) return null;
          direct ??= iso;
        } else if (eligible &&
            visited != null &&
            distance < (distances[iso] ?? double.infinity)) {
          distances[iso] = distance;
        }
      }
    }
    if (direct != null || distances.isEmpty) return direct;
    final ordered =
        distances.keys.toList()
          ..sort((a, b) => distances[a]!.compareTo(distances[b]!));
    final nearest = distances[ordered.first]!;
    if (nearest > radius ||
        (ordered.length > 1 && distances[ordered[1]]! - nearest < 8)) {
      return null;
    }
    return ordered.first;
  }
}
