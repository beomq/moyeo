import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';

class ProfileTravelMapCanvas extends StatelessWidget {
  final List<TripMapRegion> regions;
  final bool interactive;
  final ValueChanged<TripMapRegion>? onMarkerTap;
  final TileProvider? tileProvider;

  const ProfileTravelMapCanvas({
    super.key,
    required this.regions,
    required this.interactive,
    this.onMarkerTap,
    this.tileProvider,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final coordinates = [
      for (final region in regions)
        for (final point in region.boundaryPoints)
          LatLng(point.latitude, point.longitude),
    ];
    final hasRegions = coordinates.isNotEmpty;

    return FlutterMap(
      options: MapOptions(
        initialCenter: hasRegions ? coordinates.first : const LatLng(20, 0),
        initialZoom: hasRegions ? 3 : 1,
        initialCameraFit:
            hasRegions
                ? CameraFit.coordinates(
                  coordinates: coordinates,
                  padding: const EdgeInsets.all(AppSpacing.s24),
                  minZoom: 1,
                  maxZoom:
                      interactive
                          ? 8
                          : regions.length == 1
                          ? 7
                          : regions.length <= 3
                          ? 5
                          : 4,
                )
                : null,
        minZoom: 1,
        maxZoom: 12,
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all : InteractiveFlag.none,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.beomseok.moyeo',
          panBuffer: 0,
          tileProvider:
              tileProvider ?? NetworkTileProvider(silenceExceptions: true),
        ),
        PolygonLayer<TripMapRegion>(
          polygons: [
            for (final region in regions)
              Polygon<TripMapRegion>(
                points: [
                  for (final point in region.boundaryPoints)
                    LatLng(point.latitude, point.longitude),
                ],
                color: colors.primary.withValues(alpha: 0.42),
                borderColor: colors.primary.withValues(alpha: 0.92),
                borderStrokeWidth: 2.5,
                hitValue: region,
              ),
          ],
        ),
        if (onMarkerTap != null)
          MarkerLayer(
            markers: [
              for (final region in regions)
                Marker(
                  point: LatLng(
                    region.center.latitude,
                    region.center.longitude,
                  ),
                  alignment: _markerAlignmentFor(region),
                  width: 44,
                  height: 44,
                  child: _TravelCityMarker(
                    region: region,
                    onTap: () => onMarkerTap!(region),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Alignment _markerAlignmentFor(TripMapRegion target) {
    const nearbyThresholdSquared = 9.0;
    final nearby =
        regions.where((region) {
            final latitudeDelta =
                region.center.latitude - target.center.latitude;
            final longitudeDelta =
                region.center.longitude - target.center.longitude;
            return latitudeDelta * latitudeDelta +
                    longitudeDelta * longitudeDelta <
                nearbyThresholdSquared;
          }).toList()
          ..sort((a, b) => a.cityName.compareTo(b.cityName));

    if (nearby.length <= 1) return Alignment.center;

    final averageLatitude =
        nearby.fold<double>(0, (sum, region) => sum + region.center.latitude) /
        nearby.length;
    final averageLongitude =
        nearby.fold<double>(0, (sum, region) => sum + region.center.longitude) /
        nearby.length;
    final horizontalDelta = target.center.longitude - averageLongitude;
    final verticalDelta = averageLatitude - target.center.latitude;

    if (horizontalDelta.abs() > verticalDelta.abs()) {
      return horizontalDelta.isNegative
          ? Alignment.centerLeft
          : Alignment.centerRight;
    }
    return verticalDelta.isNegative
        ? Alignment.topCenter
        : Alignment.bottomCenter;
  }
}

class _TravelCityMarker extends StatelessWidget {
  final TripMapRegion region;
  final VoidCallback onTap;

  const _TravelCityMarker({required this.region, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    return Semantics(
      key: ValueKey('travel-map-marker-semantics-${region.cityName}'),
      button: true,
      excludeSemantics: true,
      label: '${region.cityName}, ${region.visitCount}번의 여행, 여행 기록 목록 열기',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Material(
              color: colors.surface,
              elevation: 3,
              shape: CircleBorder(
                side: BorderSide(color: colors.primary, width: 2),
              ),
              child: InkWell(
                key: ValueKey('travel-map-marker-${region.cityName}'),
                onTap: onTap,
                customBorder: const CircleBorder(),
                child: Icon(
                  Icons.place_rounded,
                  size: 23,
                  color: colors.primary,
                ),
              ),
            ),
          ),
          if (region.visitCount > 1)
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.surface, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${region.visitCount}',
                  style: AppTextStyles.caption.copyWith(
                    color: onPrimary,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
