import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/repositories/world_geometry_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';
import 'package:moyeo/presentation/visit_map/visit_pins.dart';
import 'package:moyeo/presentation/visit_map/world_geometry_controller.dart';

part 'map_projection.dart';

/// Reusable, offline vector map used by the visit map and share previews.
///
/// Visit frequency is encoded only by [countryVisitCounts]. Selection adds an
/// outline and never changes a country's fill. City markers are opt-in.
class CountryVisitMap extends ConsumerStatefulWidget {
  const CountryVisitMap({
    super.key,
    required this.countryVisitCounts,
    required this.cityMarkers,
    this.selectedCountryIso2,
    this.onCountryTap,
    this.showCityMarkers = false,
    this.selectedCityId,
    this.onCitiesTap,
  });

  final Map<String, int> countryVisitCounts;
  final List<VisitMapMarker> cityMarkers;
  final String? selectedCountryIso2;
  final ValueChanged<String>? onCountryTap;
  final bool showCityMarkers;
  final String? selectedCityId;
  final ValueChanged<List<String>>? onCitiesTap;

  @override
  ConsumerState<CountryVisitMap> createState() => _CountryVisitMapState();
}

class _CountryVisitMapState extends ConsumerState<CountryVisitMap>
    with AutomaticKeepAliveClientMixin {
  static const double _maxScale = 8;
  final _transformationController = TransformationController();

  @override
  bool get wantKeepAlive => _isInteractive;

  @override
  void didUpdateWidget(CountryVisitMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedCountryIso2 != widget.selectedCountryIso2) {
      _resetView();
    }
    if (oldWidget.selectedCityId == widget.selectedCityId ||
        widget.selectedCityId == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || context.size == null) return;
      final size = context.size!;
      final projection = _projectMap(
        ref.read(worldGeometryControllerProvider).countries,
        size,
        widget.selectedCountryIso2,
        widget.cityMarkers,
      );
      if (projection == null) return;
      for (final marker in widget.cityMarkers) {
        if (marker.cityId == widget.selectedCityId) {
          _focus(projection.project(marker), size, _maxScale);
          return;
        }
      }
    });
  }

  void _focus(Offset scene, Size size, double scale) {
    final delta = size.center(Offset.zero) - scene * scale;
    _transformationController.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(
        delta.dx.clamp(size.width * (1 - scale), 0.0),
        delta.dy.clamp(size.height * (1 - scale), 0.0),
        0,
      );
  }

  bool get _isInteractive =>
      widget.onCountryTap != null || widget.selectedCountryIso2 != null;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
          final projection = _projectMap(
            geometry.countries,
            size,
            widget.selectedCountryIso2,
            widget.cityMarkers,
          );
          if (projection == null) return const SizedBox.shrink();
          final map = Semantics(
            image: true,
            label:
                widget.selectedCountryIso2 == null
                    ? '방문 세계지도, ${widget.countryVisitCounts.length}개 국가'
                    : '방문 도시 지도, ${widget.cityMarkers.length}개 위치',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp:
                  widget.onCountryTap == null
                      ? null
                      : (details) {
                        final iso2 = projection.hit(
                          details.localPosition,
                          scale:
                              _transformationController.value
                                  .getMaxScaleOnAxis(),
                          visited: {
                            for (final entry
                                in widget.countryVisitCounts.entries)
                              if (entry.value > 0) entry.key.toUpperCase(),
                          },
                        );
                        if (iso2 != null) widget.onCountryTap!(iso2);
                      },
              child: CustomPaint(
                key: const ValueKey('country-visit-map-canvas'),
                painter: CountryVisitMapPainter(
                  countries: geometry.countries,
                  countryVisitCounts: widget.countryVisitCounts,
                  cityMarkers: widget.cityMarkers,
                  selectedCountryIso2: widget.selectedCountryIso2,
                  showCityMarkers: widget.showCityMarkers && !_isInteractive,
                  colors: AppColors.of(context),
                ),
                size: size,
              ),
            ),
          );
          if (!_isInteractive) return map;
          return Semantics(
            container: true,
            explicitChildNodes: true,
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    transformationController: _transformationController,
                    minScale: 1,
                    maxScale: _maxScale,
                    panEnabled: true,
                    scaleEnabled: true,
                    boundaryMargin: EdgeInsets.zero,
                    child: SizedBox.fromSize(size: size, child: map),
                  ),
                ),
                if (widget.showCityMarkers)
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: _transformationController,
                      builder: (context, _) {
                        final matrix = _transformationController.value;
                        final scale = matrix.getMaxScaleOnAxis();
                        return VisitPins(
                          size: size,
                          pointsOnly: projection.land.isEmpty,
                          points: {
                            for (final marker in widget.cityMarkers)
                              if (marker.countryIso2 ==
                                  widget.selectedCountryIso2)
                                marker: MatrixUtils.transformPoint(
                                  matrix,
                                  projection.project(marker),
                                ),
                          },
                          selectedId: widget.selectedCityId,
                          canZoom: scale < _maxScale,
                          onZoom:
                              (center) => _focus(
                                _transformationController.toScene(center),
                                size,
                                _maxScale,
                              ),
                          onChoose: widget.onCitiesTap,
                        );
                      },
                    ),
                  ),
                Positioned(
                  right: AppSpacing.s8,
                  bottom: AppSpacing.s8,
                  child: AppIconButton(
                    key: const ValueKey('visit-map-reset-world-view'),
                    icon: Icons.center_focus_strong_rounded,
                    tooltip: '지도 위치 초기화',
                    variant: AppIconButtonVariant.neutral,
                    onPressed: _resetView,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    };
  }

  void _resetView() {
    _transformationController.value = Matrix4.identity();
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
  Offset point, {
  Set<String>? fallbackCountryIso2s,
  double fallbackRadius = 22,
  double scale = 1,
  String? selectedCountryIso2,
}) {
  return _projectMap(countries, size, selectedCountryIso2, const [])?.hit(
    point,
    visited: fallbackCountryIso2s,
    radius: fallbackRadius,
    scale: scale,
  );
}

double _distanceToSegment(Offset point, Offset start, Offset end) {
  final segment = end - start;
  final lengthSquared = segment.dx * segment.dx + segment.dy * segment.dy;
  if (lengthSquared == 0) return (point - start).distance;
  final fromStart = point - start;
  final projection = ((fromStart.dx * segment.dx + fromStart.dy * segment.dy) /
          lengthSquared)
      .clamp(0.0, 1.0);
  final nearest = start + segment * projection;
  return (point - nearest).distance;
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
    final projection = _projectMap(
      countries,
      size,
      selectedCountryIso2,
      cityMarkers,
    );
    if (projection == null) return;
    if (projection.land.isEmpty && selectedCountryIso2 != null) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = colors.primary.withValues(alpha: 0.06),
      );
    }
    canvas.save();
    canvas.translate(projection.origin.dx, projection.origin.dy);
    canvas.scale(projection.factor);
    final visible =
        (-projection.origin / projection.factor) & (size / projection.factor);
    final selectedIso = selectedCountryIso2?.toUpperCase();
    final visitedBorder =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..color = (isDark ? colors.primaryLight : colors.primary).withValues(
            alpha: 0.88,
          );
    for (final country in projection.land) {
      final iso2 = country.iso2;
      final selected = selectedIso != null && iso2 == selectedIso;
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
            ..strokeWidth = selected ? 2.5 : 0.65
            ..color =
                selected
                    ? colors.primary
                    : isDark
                    ? colors.textSecondary
                    : colors.borderDark;
      for (final polygon in country.polygons) {
        if (!polygon.bounds.overlaps(visible)) continue;
        final path = polygon.path;
        canvas.drawPath(path, fill);
        canvas.drawPath(path, border);
        if (selectedIso == null && count > 0) {
          // 국경 바깥쪽 절반을 잘라 좁은 이웃 나라의 면적을 침범하지 않는다.
          canvas.save();
          canvas.clipPath(path);
          canvas.drawPath(path, visitedBorder);
          canvas.restore();
        }
      }
    }
    canvas.restore();
    if (!showCityMarkers) return;
    for (final marker in cityMarkers) {
      final center = projection.project(marker);
      canvas.drawCircle(center, 6, Paint()..color = colors.surface);
      canvas.drawCircle(center, 4.5, Paint()..color = colors.primary);
      if (marker.visitCount > 1) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: '${marker.visitCount}',
            style: TextStyle(
              color: colors.textPrimary,
              backgroundColor: colors.surface,
              fontFamily: 'SUIT',
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(canvas, center + const Offset(7, -7));
        textPainter.dispose();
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

_ProjectedPolygon _polygonPath(WorldPolygon polygon, _WorldViewport viewport) {
  final path = Path()..fillType = PathFillType.evenOdd;
  final edges = <(Offset, Offset)>[];
  for (final ring in polygon) {
    if (ring.isEmpty) continue;
    var previous = ring.first;
    var projected = viewport.project(previous.longitude, previous.latitude);
    path.moveTo(projected.dx, projected.dy);
    for (final coordinate in ring.skip(1)) {
      final from = projected;
      projected = viewport.project(coordinate.longitude, coordinate.latitude);
      if ((coordinate.longitude - previous.longitude).abs() > 180) {
        path.moveTo(projected.dx, projected.dy);
      } else {
        path.lineTo(projected.dx, projected.dy);
        edges.add((from, projected));
      }
      previous = coordinate;
    }
    path.close();
  }
  return _ProjectedPolygon(path, path.getBounds(), edges);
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

  factory _WorldViewport.fit(
    List<WorldCoordinate> points,
    Size size, {
    bool pins = false,
  }) {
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
    final horizontalPadding = (longitudeSpan * .18).clamp(
      pins ? 0.01 : 2.0,
      20.0,
    );
    final verticalPadding = (latitudeSpan * .18).clamp(pins ? 0.01 : 2.0, 12.0);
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
