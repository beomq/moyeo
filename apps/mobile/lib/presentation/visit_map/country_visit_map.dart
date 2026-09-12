import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';
import 'package:moyeo/presentation/visit_map/world_geometry_controller.dart';

/// Reusable, offline vector map used by the visit map and share previews.
///
/// Visit frequency is encoded only by [countryVisitCounts]. Selection adds an
/// outline and never changes a country's fill. City markers are opt-in.
class CountryVisitMap extends ConsumerWidget {
  const CountryVisitMap({
    super.key,
    required this.countryVisitCounts,
    required this.cityMarkers,
    this.selectedCountryIso2,
    this.onCountryTap,
    this.showCityMarkers = false,
  });

  final Map<String, int> countryVisitCounts;
  final List<VisitMapMarker> cityMarkers;
  final String? selectedCountryIso2;
  final ValueChanged<String>? onCountryTap;
  final bool showCityMarkers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final geometry = ref.watch(worldGeometryControllerProvider);
    return switch (geometry.status) {
      WorldGeometryLoadStatus.loading => const _MapMessage(
        icon: Icons.public_rounded,
        message: '세계지도를 준비하는 중...',
      ),
      WorldGeometryLoadStatus.error => _MapMessage(
        icon: Icons.map_outlined,
        message: geometry.errorMessage ?? '지도 윤곽을 불러오지 못했어요.',
        actionLabel: '다시 시도',
        onAction: ref.read(worldGeometryControllerProvider.notifier).load,
      ),
      WorldGeometryLoadStatus.data => LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return Semantics(
            image: true,
            label: '방문 세계지도, ${countryVisitCounts.length}개 국가',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp:
                  onCountryTap == null
                      ? null
                      : (details) {
                        final iso2 = hitTestWorldCountry(
                          geometry.countries,
                          size,
                          details.localPosition,
                        );
                        if (iso2 != null) onCountryTap!(iso2);
                      },
              child: CustomPaint(
                key: const ValueKey('country-visit-map-canvas'),
                painter: CountryVisitMapPainter(
                  countries: geometry.countries,
                  countryVisitCounts: countryVisitCounts,
                  cityMarkers: cityMarkers,
                  selectedCountryIso2: selectedCountryIso2,
                  showCityMarkers: showCityMarkers,
                  colors: AppColors.of(context),
                ),
                size: Size.infinite,
              ),
            ),
          );
        },
      ),
    };
  }
}

class _MapMessage extends StatelessWidget {
  const _MapMessage({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ColoredBox(
      color: colors.surface,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: colors.textSecondary),
            const SizedBox(height: 8),
            Text(message, style: TextStyle(color: colors.textSecondary)),
            if (onAction != null) ...[
              const SizedBox(height: 4),
              TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

String? hitTestWorldCountry(
  List<WorldCountryGeometry> countries,
  Size size,
  Offset point,
) {
  for (final country in countries.reversed) {
    if (country.iso2 == null) continue;
    for (final polygon in country.polygons) {
      if (_polygonPath(polygon, _WorldViewport.global(size)).contains(point)) {
        return country.iso2;
      }
    }
  }
  return null;
}

class CountryVisitMapPainter extends CustomPainter {
  CountryVisitMapPainter({
    required this.countries,
    required this.countryVisitCounts,
    required this.cityMarkers,
    required this.selectedCountryIso2,
    required this.showCityMarkers,
    required this.colors,
  });

  final List<WorldCountryGeometry> countries;
  final Map<String, int> countryVisitCounts;
  final List<VisitMapMarker> cityMarkers;
  final String? selectedCountryIso2;
  final bool showCityMarkers;
  final AppColorsExtension colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.surface);
    final isDark = colors.surface.computeLuminance() < 0.5;
    final viewport = _WorldViewport.forSelection(
      countries,
      selectedCountryIso2,
      size,
    );
    for (final country in countries) {
      final iso2 = country.iso2;
      final count = iso2 == null ? 0 : countryVisitCounts[iso2] ?? 0;
      final fill =
          Paint()
            ..style = PaintingStyle.fill
            ..color = visitFrequencyColor(
              colors.primary,
              isDark ? colors.textSecondary : colors.border,
              count,
            );
      final border =
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth =
                iso2 == selectedCountryIso2?.toUpperCase() ? 2.5 : 0.65
            ..color =
                iso2 == selectedCountryIso2?.toUpperCase()
                    ? colors.primary
                    : isDark
                    ? colors.textSecondary
                    : colors.borderDark;
      for (final polygon in country.polygons) {
        final path = _polygonPath(polygon, viewport);
        canvas.drawPath(path, fill);
        canvas.drawPath(path, border);
      }
    }
    if (!showCityMarkers) return;
    for (final marker in cityMarkers) {
      final center = viewport.project(marker.longitude, marker.latitude);
      canvas.drawCircle(center, 6, Paint()..color = colors.surface);
      canvas.drawCircle(center, 4.5, Paint()..color = colors.primary);
      if (marker.visitCount > 1) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: '${marker.visitCount}',
            style: TextStyle(
              color: colors.textPrimary,
              backgroundColor: colors.surface,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(canvas, center + const Offset(7, -7));
      }
    }
  }

  @override
  bool shouldRepaint(CountryVisitMapPainter oldDelegate) =>
      oldDelegate.countries != countries ||
      oldDelegate.countryVisitCounts != countryVisitCounts ||
      oldDelegate.cityMarkers != cityMarkers ||
      oldDelegate.selectedCountryIso2 != selectedCountryIso2 ||
      oldDelegate.showCityMarkers != showCityMarkers ||
      oldDelegate.colors != colors;
}

Color visitFrequencyColor(Color primary, Color unvisited, int count) =>
    count <= 0
        ? unvisited.withValues(alpha: 0.34)
        : primary.withValues(
          alpha: switch (count) {
            1 => 0.18,
            2 => 0.34,
            <= 4 => 0.52,
            _ => 0.72,
          },
        );

Path _polygonPath(WorldPolygon polygon, _WorldViewport viewport) {
  final path = Path()..fillType = PathFillType.evenOdd;
  for (final ring in polygon) {
    if (ring.isEmpty) continue;
    var previous = ring.first;
    var projected = viewport.project(previous.longitude, previous.latitude);
    path.moveTo(projected.dx, projected.dy);
    for (final coordinate in ring.skip(1)) {
      projected = viewport.project(coordinate.longitude, coordinate.latitude);
      if ((coordinate.longitude - previous.longitude).abs() > 180) {
        path.moveTo(projected.dx, projected.dy);
      } else {
        path.lineTo(projected.dx, projected.dy);
      }
      previous = coordinate;
    }
    path.close();
  }
  return path;
}

class _WorldViewport {
  const _WorldViewport({
    required this.size,
    required this.minLongitude,
    required this.maxLongitude,
    required this.minLatitude,
    required this.maxLatitude,
  });

  factory _WorldViewport.global(Size size) => _WorldViewport(
    size: size,
    minLongitude: -180,
    maxLongitude: 180,
    minLatitude: -90,
    maxLatitude: 90,
  );

  factory _WorldViewport.forSelection(
    List<WorldCountryGeometry> countries,
    String? selectedIso2,
    Size size,
  ) {
    if (selectedIso2 == null) return _WorldViewport.global(size);
    WorldCountryGeometry? selected;
    for (final country in countries) {
      if (country.iso2 == selectedIso2.toUpperCase()) selected = country;
    }
    if (selected == null) return _WorldViewport.global(size);
    final points = selected.polygons
        .expand((polygon) => polygon)
        .expand((ring) => ring)
        .toList(growable: false);
    if (points.isEmpty) return _WorldViewport.global(size);
    var minLongitude = points.first.longitude;
    var maxLongitude = points.first.longitude;
    var minLatitude = points.first.latitude;
    var maxLatitude = points.first.latitude;
    for (final point in points.skip(1)) {
      minLongitude =
          point.longitude < minLongitude ? point.longitude : minLongitude;
      maxLongitude =
          point.longitude > maxLongitude ? point.longitude : maxLongitude;
      minLatitude = point.latitude < minLatitude ? point.latitude : minLatitude;
      maxLatitude = point.latitude > maxLatitude ? point.latitude : maxLatitude;
    }
    final longitudeSpan = maxLongitude - minLongitude;
    final latitudeSpan = maxLatitude - minLatitude;
    if (longitudeSpan > 180) return _WorldViewport.global(size);
    final horizontalPadding = (longitudeSpan * .18).clamp(2.0, 20.0);
    final verticalPadding = (latitudeSpan * .18).clamp(2.0, 12.0);
    return _WorldViewport(
      size: size,
      minLongitude: (minLongitude - horizontalPadding).clamp(-180, 180),
      maxLongitude: (maxLongitude + horizontalPadding).clamp(-180, 180),
      minLatitude: (minLatitude - verticalPadding).clamp(-90, 90),
      maxLatitude: (maxLatitude + verticalPadding).clamp(-90, 90),
    );
  }

  final Size size;
  final double minLongitude;
  final double maxLongitude;
  final double minLatitude;
  final double maxLatitude;

  Offset project(double longitude, double latitude) {
    final longitudeSpan = maxLongitude - minLongitude;
    final latitudeSpan = maxLatitude - minLatitude;
    final dataAspect = longitudeSpan / latitudeSpan;
    final canvasAspect = size.width / size.height;
    final mapWidth =
        dataAspect > canvasAspect ? size.width : size.height * dataAspect;
    final mapHeight =
        dataAspect > canvasAspect ? size.width / dataAspect : size.height;
    final left = (size.width - mapWidth) / 2;
    final top = (size.height - mapHeight) / 2;
    return Offset(
      left + (longitude - minLongitude) / longitudeSpan * mapWidth,
      top + (maxLatitude - latitude) / latitudeSpan * mapHeight,
    );
  }
}
